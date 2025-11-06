`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: SpecularRemoval_Smooth_V3
消光处理模块
//////////////////////////////////////////////////////////////////////////////////

module SpecularRemoval_Smooth_V4 #(
    parameter IMG_HDISP = 1280,
    parameter IMG_VDISP = 720,
    parameter TARGET_LUMINANCE = 140,    
    parameter DARK_BOOST_LIMIT = 60,     
    parameter BRIGHT_SUPPRESS_LIMIT = 200 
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
        reg [7:0] sat_factor;          // 饱和度因子 0~255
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

            if (is_dark) begin
                if (boost_str_in > 0) begin
                    temp = (gain_delta * boost_str_in) >> 8;  
                    if (temp > 24) temp = 24; 
                    gain_final = 128 + temp[7:0];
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
                // 强度为0：不处理
                gain_factor_s4 <= 128;  // 1.0倍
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
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rgb_r_o <= 0;
            rgb_g_o <= 0;
            rgb_b_o <= 0;
            rgb_valid_o <= 0;
            rgb_vsync_o <= 0;
        end else begin
            if (r_mult_s5[15:7] > 255)
                rgb_r_o <= 255;
            else
                rgb_r_o <= r_mult_s5[14:7]; 
            
            if (g_mult_s5[15:7] > 255)
                rgb_g_o <= 255;
            else
                rgb_g_o <= g_mult_s5[14:7];
            
            if (b_mult_s5[15:7] > 255)
                rgb_b_o <= 255;
            else
                rgb_b_o <= b_mult_s5[14:7];
            
            rgb_valid_o <= valid_s5;
            rgb_vsync_o <= vsync_s5;
        end
    end

endmodule

