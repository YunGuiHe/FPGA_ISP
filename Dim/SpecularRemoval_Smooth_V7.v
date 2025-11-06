`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: SpecularRemoval_Smooth_V7
消光处理模块
//////////////////////////////////////////////////////////////////////////////////

module SpecularRemoval_Smooth_V7 #(
    parameter IMG_HDISP = 1280,
    parameter IMG_VDISP = 720,
    parameter TARGET_LUMINANCE = 140,    
    parameter DARK_BOOST_LIMIT = 60,     
    parameter BRIGHT_SUPPRESS_LIMIT = 200,
    parameter HIGHLIGHT_THRESHOLD = 220, 
    parameter LOW_SAT_THRESHOLD = 30     
)(
    input wire clk,
    input wire rst_n,
    
    // 输入RGB信号
    input wire [7:0] rgb_r_i,
    input wire [7:0] rgb_g_i,
    input wire [7:0] rgb_b_i,
    input wire rgb_valid_i,
    input wire rgb_vsync_i,
    
    // 控制参数
    input wire [7:0] strength,          
    input wire [7:0] boost_strength,    
    input wire [7:0] detail_comp_strength,
    
    // 输出RGB信号
    output reg [7:0] rgb_r_o,
    output reg [7:0] rgb_g_o,
    output reg [7:0] rgb_b_o,
    output reg rgb_valid_o,
    output reg rgb_vsync_o
);

    // Stage 1-3: RGB2YUV转换 (3级流水线)
    wire [7:0] yuv_y;
    wire yuv_valid, yuv_vsync;
    
    RGB2YUV_Optimized u_rgb2yuv (
        .clk(clk),
        .rst_n(rst_n),
        .rgb_r(rgb_r_i),
        .rgb_g(rgb_g_i),
        .rgb_b(rgb_b_i),
        .rgb_valid(rgb_valid_i),
        .rgb_vsync(rgb_vsync_i),
        .yuv_y(yuv_y),
        .yuv_valid(yuv_valid),
        .yuv_vsync(yuv_vsync)
    );
    
    // Stage 1-2: RGB2HSV转换 (2级流水线)
    wire [7:0] hsv_h, hsv_s, hsv_v;
    wire hsv_valid, hsv_vsync;
    
    RGB2HSV_Correct u_rgb2hsv (
        .clk(clk),
        .rst_n(rst_n),
        .rgb_r(rgb_r_i),
        .rgb_g(rgb_g_i),
        .rgb_b(rgb_b_i),
        .rgb_valid(rgb_valid_i),
        .rgb_vsync(rgb_vsync_i),
        .hsv_h(hsv_h),
        .hsv_s(hsv_s),
        .hsv_v(hsv_v),
        .hsv_valid(hsv_valid),
        .hsv_vsync(hsv_vsync)
    );

    reg [7:0] rgb_r_d[0:2];
    reg [7:0] rgb_g_d[0:2];
    reg [7:0] rgb_b_d[0:2];
    reg valid_d[0:2];
    reg vsync_d[0:2];

    reg [7:0] hsv_s_d;
    
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 3; i = i + 1) begin
                rgb_r_d[i] <= 0;
                rgb_g_d[i] <= 0;
                rgb_b_d[i] <= 0;
                valid_d[i] <= 0;
                vsync_d[i] <= 0;
            end
            hsv_s_d <= 0;
        end else begin
            rgb_r_d[0] <= rgb_r_i;
            rgb_g_d[0] <= rgb_g_i;
            rgb_b_d[0] <= rgb_b_i;
            valid_d[0] <= rgb_valid_i;
            vsync_d[0] <= rgb_vsync_i;
            
            for (i = 1; i < 3; i = i + 1) begin
                rgb_r_d[i] <= rgb_r_d[i-1];
                rgb_g_d[i] <= rgb_g_d[i-1];
                rgb_b_d[i] <= rgb_b_d[i-1];
                valid_d[i] <= valid_d[i-1];
                vsync_d[i] <= vsync_d[i-1];
            end
            
            hsv_s_d <= hsv_s;
        end
    end

    // Stage 4: 计算全范围自适应增益系数
    reg [7:0] gain_factor_s4;  
    reg [7:0] r_s4, g_s4, b_s4, y_s4, s_s4;
    reg valid_s4, vsync_s4;
    
    // 计算全范围自适应增益
    function [7:0] calculate_adaptive_gain;
        input [7:0] y_in;              // 当前亮度
        input [7:0] s_in;              // 当前饱和度
        input [7:0] target_lum;        // 目标亮度
        input [7:0] strength_in;       // 处理强度
        input [7:0] boost_str_in;      // 暗部增强强度
        
        reg is_dark;                   // 是否为暗部
        reg [7:0] y_diff_abs;          // 亮度差值绝对值
        reg [15:0] gain_delta;         // 增益偏移量
        reg [7:0] sat_factor;          // 饱和度因子
        reg [15:0] temp;
        reg [7:0] gain_final;          // 最终增益
        
        begin
            is_dark = (y_in < target_lum);
            if (is_dark) begin
                y_diff_abs = target_lum - y_in;
            end else begin
                y_diff_abs = y_in - target_lum;
            end
            sat_factor = (255 - s_in) >> 1;
            temp = y_diff_abs * strength_in;     
            temp = (temp * sat_factor) >> 12;     
            if (temp > 5) temp = 5;            
            gain_delta = temp;
            
            // 计算最终增益
            if (is_dark) begin
               
                if (boost_str_in > 0) begin
                    temp = (gain_delta * boost_str_in) >> 8; 
                    if (temp > 24) temp = 24; 
                    //gain_final = 128 + temp[7:0];
                    gain_final = 128;
                    if (gain_final > 160) gain_final = 160; 
                end else begin
                    gain_final = 128;  
                end
            end else begin
                temp = gain_delta;
                if (temp > 100) temp = 100;  
                gain_final = 128 - temp[7:0];
                if (gain_final < 32) gain_final = 32; 
            end
            calculate_adaptive_gain = gain_final;
        end
    endfunction
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gain_factor_s4 <= 128;
            r_s4 <= 0; g_s4 <= 0; b_s4 <= 0;
            y_s4 <= 0; s_s4 <= 0;
            valid_s4 <= 0; vsync_s4 <= 0;
        end else begin
            r_s4 <= rgb_r_d[2];
            g_s4 <= rgb_g_d[2];
            b_s4 <= rgb_b_d[2];
            y_s4 <= yuv_y;
            s_s4 <= hsv_s_d;
            valid_s4 <= yuv_valid;
            vsync_s4 <= yuv_vsync;
            if (strength == 0) begin
                gain_factor_s4 <= 128;  
            end else begin
                gain_factor_s4 <= calculate_adaptive_gain(
                    yuv_y, 
                    hsv_s_d, 
                    TARGET_LUMINANCE, 
                    strength, 
                    boost_strength
                );
            end
        end
    end
    
    // Stage 5: RGB增益调整
    reg [15:0] r_mult_s5, g_mult_s5, b_mult_s5;
    reg valid_s5, vsync_s5;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_mult_s5 <= 0;
            g_mult_s5 <= 0;
            b_mult_s5 <= 0;
            valid_s5 <= 0;
            vsync_s5 <= 0;
        end else begin
            // RGB × gain_factor (gain_factor: 128=1.0倍)
            r_mult_s5 <= r_s4 * gain_factor_s4;
            g_mult_s5 <= g_s4 * gain_factor_s4;
            b_mult_s5 <= b_s4 * gain_factor_s4;
            valid_s5 <= valid_s4;
            vsync_s5 <= vsync_s4;
        end
    end
    
    // Stage 6: 移位并限幅输出
    reg [7:0] rgb_r_s6, rgb_g_s6, rgb_b_s6;
    reg [7:0] y_s6, s_s6; 
    reg valid_s6, vsync_s6;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rgb_r_s6 <= 0;
            rgb_g_s6 <= 0;
            rgb_b_s6 <= 0;
            y_s6 <= 0;
            s_s6 <= 0;
            valid_s6 <= 0;
            vsync_s6 <= 0;
        end else begin
            if (r_mult_s5[15:7] > 255)
                rgb_r_s6 <= 255;
            else
                rgb_r_s6 <= r_mult_s5[14:7]; 
            
            if (g_mult_s5[15:7] > 255)
                rgb_g_s6 <= 255;
            else
                rgb_g_s6 <= g_mult_s5[14:7];
            
            if (b_mult_s5[15:7] > 255)
                rgb_b_s6 <= 255;
            else
                rgb_b_s6 <= b_mult_s5[14:7];
            
            y_s6 <= y_s4;  
            s_s6 <= s_s4;  
            valid_s6 <= valid_s5;
            vsync_s6 <= vsync_s5;
        end
    end

    // Stage 7-9: 高斯滤波细节补偿
    
    // Stage 7: 使用IP核构建3x3窗口
    wire [7:0] matrix_r_p11, matrix_r_p12, matrix_r_p13;
    wire [7:0] matrix_r_p21, matrix_r_p22, matrix_r_p23;
    wire [7:0] matrix_r_p31, matrix_r_p32, matrix_r_p33;
    
    wire [7:0] matrix_g_p11, matrix_g_p12, matrix_g_p13;
    wire [7:0] matrix_g_p21, matrix_g_p22, matrix_g_p23;
    wire [7:0] matrix_g_p31, matrix_g_p32, matrix_g_p33;
    
    wire [7:0] matrix_b_p11, matrix_b_p12, matrix_b_p13;
    wire [7:0] matrix_b_p21, matrix_b_p22, matrix_b_p23;
    wire [7:0] matrix_b_p31, matrix_b_p32, matrix_b_p33;
    
    wire [7:0] matrix_y_p11, matrix_y_p12, matrix_y_p13;
    wire [7:0] matrix_y_p21, matrix_y_p22, matrix_y_p23;
    wire [7:0] matrix_y_p31, matrix_y_p32, matrix_y_p33;
    
    wire [7:0] matrix_s_p11, matrix_s_p12, matrix_s_p13;
    wire [7:0] matrix_s_p21, matrix_s_p22, matrix_s_p23;
    wire [7:0] matrix_s_p31, matrix_s_p32, matrix_s_p33;
    
    wire matrix_valid_s7, matrix_vsync_s7;

    VIP_Matrix_Generate_3X3_8Bit #(
        .IMG_HDISP(IMG_HDISP),
        .IMG_VDISP(IMG_VDISP)
    ) u_matrix_r (
        .clk(clk),
        .rst_n(rst_n),
        .per_frame_vsync(vsync_s6),
        .per_frame_href(valid_s6),
        .per_frame_hsync(valid_s6),
        .per_img_Y(rgb_r_s6),
        .matrix_frame_vsync(matrix_vsync_s7),
        .matrix_frame_href(matrix_valid_s7),
        .matrix_frame_hsync(),
        .matrix_p11(matrix_r_p11), .matrix_p12(matrix_r_p12), .matrix_p13(matrix_r_p13),
        .matrix_p21(matrix_r_p21), .matrix_p22(matrix_r_p22), .matrix_p23(matrix_r_p23),
        .matrix_p31(matrix_r_p31), .matrix_p32(matrix_r_p32), .matrix_p33(matrix_r_p33)
    );

    VIP_Matrix_Generate_3X3_8Bit #(
        .IMG_HDISP(IMG_HDISP),
        .IMG_VDISP(IMG_VDISP)
    ) u_matrix_g (
        .clk(clk),
        .rst_n(rst_n),
        .per_frame_vsync(vsync_s6),
        .per_frame_href(valid_s6),
        .per_frame_hsync(valid_s6),
        .per_img_Y(rgb_g_s6),
        .matrix_frame_vsync(),
        .matrix_frame_href(),
        .matrix_frame_hsync(),
        .matrix_p11(matrix_g_p11), .matrix_p12(matrix_g_p12), .matrix_p13(matrix_g_p13),
        .matrix_p21(matrix_g_p21), .matrix_p22(matrix_g_p22), .matrix_p23(matrix_g_p23),
        .matrix_p31(matrix_g_p31), .matrix_p32(matrix_g_p32), .matrix_p33(matrix_g_p33)
    );

    VIP_Matrix_Generate_3X3_8Bit #(
        .IMG_HDISP(IMG_HDISP),
        .IMG_VDISP(IMG_VDISP)
    ) u_matrix_b (
        .clk(clk),
        .rst_n(rst_n),
        .per_frame_vsync(vsync_s6),
        .per_frame_href(valid_s6),
        .per_frame_hsync(valid_s6),
        .per_img_Y(rgb_b_s6),
        .matrix_frame_vsync(),
        .matrix_frame_href(),
        .matrix_frame_hsync(),
        .matrix_p11(matrix_b_p11), .matrix_p12(matrix_b_p12), .matrix_p13(matrix_b_p13),
        .matrix_p21(matrix_b_p21), .matrix_p22(matrix_b_p22), .matrix_p23(matrix_b_p23),
        .matrix_p31(matrix_b_p31), .matrix_p32(matrix_b_p32), .matrix_p33(matrix_b_p33)
    );


    VIP_Matrix_Generate_3X3_8Bit #(
        .IMG_HDISP(IMG_HDISP),
        .IMG_VDISP(IMG_VDISP)
    ) u_matrix_y (
        .clk(clk),
        .rst_n(rst_n),
        .per_frame_vsync(vsync_s6),
        .per_frame_href(valid_s6),
        .per_frame_hsync(valid_s6),
        .per_img_Y(y_s6),
        .matrix_frame_vsync(),
        .matrix_frame_href(),
        .matrix_frame_hsync(),
        .matrix_p11(matrix_y_p11), .matrix_p12(matrix_y_p12), .matrix_p13(matrix_y_p13),
        .matrix_p21(matrix_y_p21), .matrix_p22(matrix_y_p22), .matrix_p23(matrix_y_p23),
        .matrix_p31(matrix_y_p31), .matrix_p32(matrix_y_p32), .matrix_p33(matrix_y_p33)
    );
    
    VIP_Matrix_Generate_3X3_8Bit #(
        .IMG_HDISP(IMG_HDISP),
        .IMG_VDISP(IMG_VDISP)
    ) u_matrix_s (
        .clk(clk),
        .rst_n(rst_n),
        .per_frame_vsync(vsync_s6),
        .per_frame_href(valid_s6),
        .per_frame_hsync(valid_s6),
        .per_img_Y(s_s6),
        .matrix_frame_vsync(),
        .matrix_frame_href(),
        .matrix_frame_hsync(),
        .matrix_p11(matrix_s_p11), .matrix_p12(matrix_s_p12), .matrix_p13(matrix_s_p13),
        .matrix_p21(matrix_s_p21), .matrix_p22(matrix_s_p22), .matrix_p23(matrix_s_p23),
        .matrix_p31(matrix_s_p31), .matrix_p32(matrix_s_p32), .matrix_p33(matrix_s_p33)
    );
    
    // Stage 8: 高斯滤波计算
    reg [7:0] gaussian_r_s8, gaussian_g_s8, gaussian_b_s8;
    reg [7:0] center_r_s8, center_g_s8, center_b_s8;
    reg [7:0] blend_weight_s8;  
    reg valid_s8, vsync_s8;
    reg [15:0] weighted_sum_r_s8, weighted_sum_g_s8, weighted_sum_b_s8;
    reg [7:0] total_weight_s8;
    reg [3:0] gauss_weight; 
    reg [31:0] temp_calc; 
    wire [15:0] reciprocal_weight;
    wire [15:0] reciprocal_hl_range;
    
    Reciprocal_LUT u_reciprocal_weight (
        .value(total_weight_s8),
        .reciprocal(reciprocal_weight)
    );
    
    localparam HL_RANGE = 255 - HIGHLIGHT_THRESHOLD;
    Reciprocal_LUT u_reciprocal_hl_range (
        .value(HL_RANGE),
        .reciprocal(reciprocal_hl_range)
    );
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gaussian_r_s8 <= 0;
            gaussian_g_s8 <= 0;
            gaussian_b_s8 <= 0;
            center_r_s8 <= 0;
            center_g_s8 <= 0;
            center_b_s8 <= 0;
            blend_weight_s8 <= 0;
            valid_s8 <= 0;
            vsync_s8 <= 0;
        end else begin
            center_r_s8 <= matrix_r_p22;
            center_g_s8 <= matrix_g_p22;
            center_b_s8 <= matrix_b_p22;
            if (matrix_y_p22 > HIGHLIGHT_THRESHOLD && matrix_s_p22 < LOW_SAT_THRESHOLD) begin
                weighted_sum_r_s8 = 0;
                weighted_sum_g_s8 = 0;
                weighted_sum_b_s8 = 0;
                total_weight_s8 = 0;
                if (matrix_y_p11 <= HIGHLIGHT_THRESHOLD || matrix_s_p11 >= LOW_SAT_THRESHOLD) begin
                    gauss_weight = 1;
                    weighted_sum_r_s8 = weighted_sum_r_s8 + (matrix_r_p11 * gauss_weight);
                    weighted_sum_g_s8 = weighted_sum_g_s8 + (matrix_g_p11 * gauss_weight);
                    weighted_sum_b_s8 = weighted_sum_b_s8 + (matrix_b_p11 * gauss_weight);
                    total_weight_s8 = total_weight_s8 + gauss_weight;
                end
                if (matrix_y_p12 <= HIGHLIGHT_THRESHOLD || matrix_s_p12 >= LOW_SAT_THRESHOLD) begin
                    gauss_weight = 2;
                    weighted_sum_r_s8 = weighted_sum_r_s8 + (matrix_r_p12 * gauss_weight);
                    weighted_sum_g_s8 = weighted_sum_g_s8 + (matrix_g_p12 * gauss_weight);
                    weighted_sum_b_s8 = weighted_sum_b_s8 + (matrix_b_p12 * gauss_weight);
                    total_weight_s8 = total_weight_s8 + gauss_weight;
                end
                if (matrix_y_p13 <= HIGHLIGHT_THRESHOLD || matrix_s_p13 >= LOW_SAT_THRESHOLD) begin
                    gauss_weight = 1;
                    weighted_sum_r_s8 = weighted_sum_r_s8 + (matrix_r_p13 * gauss_weight);
                    weighted_sum_g_s8 = weighted_sum_g_s8 + (matrix_g_p13 * gauss_weight);
                    weighted_sum_b_s8 = weighted_sum_b_s8 + (matrix_b_p13 * gauss_weight);
                    total_weight_s8 = total_weight_s8 + gauss_weight;
                end
                if (matrix_y_p21 <= HIGHLIGHT_THRESHOLD || matrix_s_p21 >= LOW_SAT_THRESHOLD) begin
                    gauss_weight = 2;
                    weighted_sum_r_s8 = weighted_sum_r_s8 + (matrix_r_p21 * gauss_weight);
                    weighted_sum_g_s8 = weighted_sum_g_s8 + (matrix_g_p21 * gauss_weight);
                    weighted_sum_b_s8 = weighted_sum_b_s8 + (matrix_b_p21 * gauss_weight);
                    total_weight_s8 = total_weight_s8 + gauss_weight;
                end
                
                if (matrix_y_p23 <= HIGHLIGHT_THRESHOLD || matrix_s_p23 >= LOW_SAT_THRESHOLD) begin
                    gauss_weight = 2;
                    weighted_sum_r_s8 = weighted_sum_r_s8 + (matrix_r_p23 * gauss_weight);
                    weighted_sum_g_s8 = weighted_sum_g_s8 + (matrix_g_p23 * gauss_weight);
                    weighted_sum_b_s8 = weighted_sum_b_s8 + (matrix_b_p23 * gauss_weight);
                    total_weight_s8 = total_weight_s8 + gauss_weight;
                end

                if (matrix_y_p31 <= HIGHLIGHT_THRESHOLD || matrix_s_p31 >= LOW_SAT_THRESHOLD) begin
                    gauss_weight = 1;
                    weighted_sum_r_s8 = weighted_sum_r_s8 + (matrix_r_p31 * gauss_weight);
                    weighted_sum_g_s8 = weighted_sum_g_s8 + (matrix_g_p31 * gauss_weight);
                    weighted_sum_b_s8 = weighted_sum_b_s8 + (matrix_b_p31 * gauss_weight);
                    total_weight_s8 = total_weight_s8 + gauss_weight;
                end

                if (matrix_y_p32 <= HIGHLIGHT_THRESHOLD || matrix_s_p32 >= LOW_SAT_THRESHOLD) begin
                    gauss_weight = 2;
                    weighted_sum_r_s8 = weighted_sum_r_s8 + (matrix_r_p32 * gauss_weight);
                    weighted_sum_g_s8 = weighted_sum_g_s8 + (matrix_g_p32 * gauss_weight);
                    weighted_sum_b_s8 = weighted_sum_b_s8 + (matrix_b_p32 * gauss_weight);
                    total_weight_s8 = total_weight_s8 + gauss_weight;
                end

                if (matrix_y_p33 <= HIGHLIGHT_THRESHOLD || matrix_s_p33 >= LOW_SAT_THRESHOLD) begin
                    gauss_weight = 1;
                    weighted_sum_r_s8 = weighted_sum_r_s8 + (matrix_r_p33 * gauss_weight);
                    weighted_sum_g_s8 = weighted_sum_g_s8 + (matrix_g_p33 * gauss_weight);
                    weighted_sum_b_s8 = weighted_sum_b_s8 + (matrix_b_p33 * gauss_weight);
                    total_weight_s8 = total_weight_s8 + gauss_weight;
                end

                if (total_weight_s8 > 0) begin
                    temp_calc = weighted_sum_r_s8 * reciprocal_weight;
                    gaussian_r_s8 <= temp_calc[23:16];
                    
                    temp_calc = weighted_sum_g_s8 * reciprocal_weight;
                    gaussian_g_s8 <= temp_calc[23:16];
                    
                    temp_calc = weighted_sum_b_s8 * reciprocal_weight;
                    gaussian_b_s8 <= temp_calc[23:16];

                    temp_calc = matrix_y_p22 - HIGHLIGHT_THRESHOLD;  // 0~35
                    
                    if (temp_calc < 16) begin
                        temp_calc = temp_calc >> 1;  // diff / 2
                    end else if (temp_calc < 28) begin
                        temp_calc = 8 + ((temp_calc - 16) >> 2);  // 8 + (diff-16)/4
                    end else begin
                        temp_calc = 11 + ((temp_calc - 28) >> 3);  // 11 + (diff-28)/8
                    end
                    temp_calc = (temp_calc * detail_comp_strength) >> 8;
                    if (temp_calc > 64)
                        blend_weight_s8 <= 64;
                    else
                        blend_weight_s8 <= temp_calc[7:0];
                end else begin
                    gaussian_r_s8 <= matrix_r_p22;
                    gaussian_g_s8 <= matrix_g_p22;
                    gaussian_b_s8 <= matrix_b_p22;
                    blend_weight_s8 <= 0;
                end
            end else begin
                gaussian_r_s8 <= matrix_r_p22;
                gaussian_g_s8 <= matrix_g_p22;
                gaussian_b_s8 <= matrix_b_p22;
                blend_weight_s8 <= 0;
            end
            
            valid_s8 <= matrix_valid_s7;
            vsync_s8 <= matrix_vsync_s7;
        end
    end
    
    // Stage 9: 自适应融合输
    reg [15:0] temp_r_s9, temp_g_s9, temp_b_s9;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rgb_r_o <= 0;
            rgb_g_o <= 0;
            rgb_b_o <= 0;
            rgb_valid_o <= 0;
            rgb_vsync_o <= 0;
        end else begin
            if (blend_weight_s8 > 0) begin
                temp_r_s9 = center_r_s8 * (255 - blend_weight_s8) + gaussian_r_s8 * blend_weight_s8;
                temp_g_s9 = center_g_s8 * (255 - blend_weight_s8) + gaussian_g_s8 * blend_weight_s8;
                temp_b_s9 = center_b_s8 * (255 - blend_weight_s8) + gaussian_b_s8 * blend_weight_s8;
                
                rgb_r_o <= temp_r_s9[15:8]; 
                rgb_g_o <= temp_g_s9[15:8];
                rgb_b_o <= temp_b_s9[15:8];
            end else begin
                rgb_r_o <= center_r_s8;
                rgb_g_o <= center_g_s8;
                rgb_b_o <= center_b_s8;
            end
            
            rgb_valid_o <= valid_s8;
            rgb_vsync_o <= vsync_s8;
        end
    end

endmodule

