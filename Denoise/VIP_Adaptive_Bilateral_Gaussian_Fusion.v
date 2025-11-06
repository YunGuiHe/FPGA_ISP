`timescale 1ns/1ps

/*-----------------------------------------------------------------------
Module: VIP_Adaptive_Bilateral_Gaussian_Fusion
自适应双边滤波与高斯滤波融合降噪模块
-----------------------------------------------------------------------*/

module VIP_Adaptive_Bilateral_Gaussian_Fusion
#(
    parameter   [13:0]  IMG_HDISP = 1280,
    parameter   [13:0]  IMG_VDISP = 720
)
(
    // Global clock and reset
    input               clk,
    input               rst_n,

    // Enable control
    input               denoise_enable,

    // AE gain (用于融合权重自适应)
    input       [7:0]   ae_gain,

    // Input image data
    input               in_vsync,
    input               in_href,
    input       [7:0]   in_r,
    input       [7:0]   in_g,
    input       [7:0]   in_b,

    // Output image data
    output reg          out_vsync,
    output reg          out_href,
    output reg  [7:0]   out_r,
    output reg  [7:0]   out_g,
    output reg  [7:0]   out_b
);

    // R通道矩阵
    wire                mat_vsync;
    wire                mat_href;
    wire                mat_hsync_unused;
    wire [7:0] r11,r12,r13,r21,r22,r23,r31,r32,r33;
    VIP_Matrix_Generate_3X3_8Bit #(
        .IMG_HDISP(IMG_HDISP),
        .IMG_VDISP(IMG_VDISP)
    ) u_mat_r (
        .clk                    (clk),
        .rst_n                  (rst_n),
        .per_frame_vsync        (in_vsync),
        .per_frame_href         (in_href),
        .per_frame_hsync        (in_href),
        .per_img_Y              (in_r),
        .matrix_frame_vsync     (mat_vsync),
        .matrix_frame_href      (mat_href),
        .matrix_frame_hsync     (mat_hsync_unused),
        .matrix_p11             (r11), .matrix_p12 (r12), .matrix_p13 (r13),
        .matrix_p21             (r21), .matrix_p22 (r22), .matrix_p23 (r23),
        .matrix_p31             (r31), .matrix_p32 (r32), .matrix_p33 (r33)
    );

    // G通道矩阵
    wire [7:0] g11,g12,g13,g21,g22,g23,g31,g32,g33;
    VIP_Matrix_Generate_3X3_8Bit #(
        .IMG_HDISP(IMG_HDISP),
        .IMG_VDISP(IMG_VDISP)
    ) u_mat_g (
        .clk                    (clk),
        .rst_n                  (rst_n),
        .per_frame_vsync        (in_vsync),
        .per_frame_href         (in_href),
        .per_frame_hsync        (in_href),
        .per_img_Y              (in_g),
        .matrix_frame_vsync     (),
        .matrix_frame_href      (),
        .matrix_frame_hsync     (),
        .matrix_p11             (g11), .matrix_p12 (g12), .matrix_p13 (g13),
        .matrix_p21             (g21), .matrix_p22 (g22), .matrix_p23 (g23),
        .matrix_p31             (g31), .matrix_p32 (g32), .matrix_p33 (g33)
    );

    // B通道矩阵
    wire [7:0] b11,b12,b13,b21,b22,b23,b31,b32,b33;
    VIP_Matrix_Generate_3X3_8Bit #(
        .IMG_HDISP(IMG_HDISP),
        .IMG_VDISP(IMG_VDISP)
    ) u_mat_b (
        .clk                    (clk),
        .rst_n                  (rst_n),
        .per_frame_vsync        (in_vsync),
        .per_frame_href         (in_href),
        .per_frame_hsync        (in_href),
        .per_img_Y              (in_b),
        .matrix_frame_vsync     (),
        .matrix_frame_href      (),
        .matrix_frame_hsync     (),
        .matrix_p11             (b11), .matrix_p12 (b12), .matrix_p13 (b13),
        .matrix_p21             (b21), .matrix_p22 (b22), .matrix_p23 (b23),
        .matrix_p31             (b31), .matrix_p32 (b32), .matrix_p33 (b33)
    );
    // 空间高斯权重 Gs
    wire [3:0] gs11=4'd1, gs12=4'd2, gs13=4'd1;
    wire [3:0] gs21=4'd2, gs22=4'd4, gs23=4'd2;
    wire [3:0] gs31=4'd1, gs32=4'd2, gs33=4'd1;   
    // σ参数
    reg [7:0] sigma_sq_shift_bilateral;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) 
            sigma_sq_shift_bilateral <= 8'd8;
        else begin
            if(ae_gain >= 8'd80)       sigma_sq_shift_bilateral <= 8'd9;  
            else if(ae_gain >= 8'd48)  sigma_sq_shift_bilateral <= 8'd8;  
            else if(ae_gain >= 8'd28)  sigma_sq_shift_bilateral <= 8'd8;  
            else                        sigma_sq_shift_bilateral <= 8'd7;  
        end
    end
    
    // 计算RGB欧氏距离平方
    function [17:0] rgb_dist_sq;
        input [7:0] r1,g1,b1, r2,g2,b2;
        reg signed [8:0] dr,dg,db;
        begin
            dr = r1 - r2;
            dg = g1 - g2;
            db = b1 - b2;
            rgb_dist_sq = dr*dr + dg*dg + db*db;
        end
    endfunction
    
    wire [17:0] d2_11 = rgb_dist_sq(r11,g11,b11, r22,g22,b22);
    wire [17:0] d2_12 = rgb_dist_sq(r12,g12,b12, r22,g22,b22);
    wire [17:0] d2_13 = rgb_dist_sq(r13,g13,b13, r22,g22,b22);
    wire [17:0] d2_21 = rgb_dist_sq(r21,g21,b21, r22,g22,b22);
    wire [17:0] d2_22 = 18'd0;
    wire [17:0] d2_23 = rgb_dist_sq(r23,g23,b23, r22,g22,b22);
    wire [17:0] d2_31 = rgb_dist_sq(r31,g31,b31, r22,g22,b22);
    wire [17:0] d2_32 = rgb_dist_sq(r32,g32,b32, r22,g22,b22);
    wire [17:0] d2_33 = rgb_dist_sq(r33,g33,b33, r22,g22,b22);
    
    // 范围权重LUT
    function [7:0] range_weight_lut;
        input [7:0] d_norm;
        begin
            case(d_norm)
                8'd0:    range_weight_lut = 8'd255;
                8'd1:    range_weight_lut = 8'd94;
                8'd2:    range_weight_lut = 8'd34;
                8'd3:    range_weight_lut = 8'd13;
                8'd4:    range_weight_lut = 8'd5;
                8'd5:    range_weight_lut = 8'd2;
                8'd6:    range_weight_lut = 8'd2;
                8'd7:    range_weight_lut = 8'd2;
                default: range_weight_lut = 8'd2;
            endcase
        end
    endfunction
    
    // 双边滤波的范围权重
    wire [7:0] gr_bf11 = range_weight_lut(d2_11 >> sigma_sq_shift_bilateral);
    wire [7:0] gr_bf12 = range_weight_lut(d2_12 >> sigma_sq_shift_bilateral);
    wire [7:0] gr_bf13 = range_weight_lut(d2_13 >> sigma_sq_shift_bilateral);
    wire [7:0] gr_bf21 = range_weight_lut(d2_21 >> sigma_sq_shift_bilateral);
    wire [7:0] gr_bf22 = 8'd255;
    wire [7:0] gr_bf23 = range_weight_lut(d2_23 >> sigma_sq_shift_bilateral);
    wire [7:0] gr_bf31 = range_weight_lut(d2_31 >> sigma_sq_shift_bilateral);
    wire [7:0] gr_bf32 = range_weight_lut(d2_32 >> sigma_sq_shift_bilateral);
    wire [7:0] gr_bf33 = range_weight_lut(d2_33 >> sigma_sq_shift_bilateral);
    
    // 双边滤波组合权重
    wire [11:0] w_bf11 = gs11 * gr_bf11;
    wire [11:0] w_bf12 = gs12 * gr_bf12;
    wire [11:0] w_bf13 = gs13 * gr_bf13;
    wire [11:0] w_bf21 = gs21 * gr_bf21;
    wire [11:0] w_bf22 = gs22 * gr_bf22;
    wire [11:0] w_bf23 = gs23 * gr_bf23;
    wire [11:0] w_bf31 = gs31 * gr_bf31;
    wire [11:0] w_bf32 = gs32 * gr_bf32;
    wire [11:0] w_bf33 = gs33 * gr_bf33;
    
    // *** 流水线寄存器***
    reg [11:0] w_bf11_r, w_bf12_r, w_bf13_r, w_bf21_r, w_bf22_r, w_bf23_r, w_bf31_r, w_bf32_r, w_bf33_r;
    reg [7:0] r11_r, r12_r, r13_r, r21_r, r22_r, r23_r, r31_r, r32_r, r33_r;
    reg [7:0] g11_r, g12_r, g13_r, g21_r, g22_r, g23_r, g31_r, g32_r, g33_r;
    reg [7:0] b11_r, b12_r, b13_r, b21_r, b22_r, b23_r, b31_r, b32_r, b33_r;
    
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            w_bf11_r <= 12'd0; w_bf12_r <= 12'd0; w_bf13_r <= 12'd0;
            w_bf21_r <= 12'd0; w_bf22_r <= 12'd0; w_bf23_r <= 12'd0;
            w_bf31_r <= 12'd0; w_bf32_r <= 12'd0; w_bf33_r <= 12'd0;
            r11_r <= 8'd0; r12_r <= 8'd0; r13_r <= 8'd0;
            r21_r <= 8'd0; r22_r <= 8'd0; r23_r <= 8'd0;
            r31_r <= 8'd0; r32_r <= 8'd0; r33_r <= 8'd0;
            g11_r <= 8'd0; g12_r <= 8'd0; g13_r <= 8'd0;
            g21_r <= 8'd0; g22_r <= 8'd0; g23_r <= 8'd0;
            g31_r <= 8'd0; g32_r <= 8'd0; g33_r <= 8'd0;
            b11_r <= 8'd0; b12_r <= 8'd0; b13_r <= 8'd0;
            b21_r <= 8'd0; b22_r <= 8'd0; b23_r <= 8'd0;
            b31_r <= 8'd0; b32_r <= 8'd0; b33_r <= 8'd0;
        end else begin
            w_bf11_r <= w_bf11; w_bf12_r <= w_bf12; w_bf13_r <= w_bf13;
            w_bf21_r <= w_bf21; w_bf22_r <= w_bf22; w_bf23_r <= w_bf23;
            w_bf31_r <= w_bf31; w_bf32_r <= w_bf32; w_bf33_r <= w_bf33;
            r11_r <= r11; r12_r <= r12; r13_r <= r13;
            r21_r <= r21; r22_r <= r22; r23_r <= r23;
            r31_r <= r31; r32_r <= r32; r33_r <= r33;
            g11_r <= g11; g12_r <= g12; g13_r <= g13;
            g21_r <= g21; g22_r <= g22; g23_r <= g23;
            g31_r <= g31; g32_r <= g32; g33_r <= g33;
            b11_r <= b11; b12_r <= b12; b13_r <= b13;
            b21_r <= b21; b22_r <= b22; b23_r <= b23;
            b31_r <= b31; b32_r <= b32; b33_r <= b33;
        end
    end
    
    // 双边滤波加权求和 
    wire [23:0] sum_bf_wr = w_bf11_r*r11_r + w_bf12_r*r12_r + w_bf13_r*r13_r
                          + w_bf21_r*r21_r + w_bf22_r*r22_r + w_bf23_r*r23_r
                          + w_bf31_r*r31_r + w_bf32_r*r32_r + w_bf33_r*r33_r;
    
    wire [23:0] sum_bf_wg = w_bf11_r*g11_r + w_bf12_r*g12_r + w_bf13_r*g13_r
                          + w_bf21_r*g21_r + w_bf22_r*g22_r + w_bf23_r*g23_r
                          + w_bf31_r*g31_r + w_bf32_r*g32_r + w_bf33_r*g33_r;
    
    wire [23:0] sum_bf_wb = w_bf11_r*b11_r + w_bf12_r*b12_r + w_bf13_r*b13_r
                          + w_bf21_r*b21_r + w_bf22_r*b22_r + w_bf23_r*b23_r
                          + w_bf31_r*b31_r + w_bf32_r*b32_r + w_bf33_r*b33_r;
    
    wire [15:0] sum_bf_w = w_bf11_r + w_bf12_r + w_bf13_r
                         + w_bf21_r + w_bf22_r + w_bf23_r
                         + w_bf31_r + w_bf32_r + w_bf33_r;
    
    localparam [7:0] SIGMA_SQ_SHIFT_GAUSSIAN = 8'd15;
    
    // 高斯滤波的范围权重
    wire [7:0] gr_gf11 = range_weight_lut(d2_11 >> SIGMA_SQ_SHIFT_GAUSSIAN);
    wire [7:0] gr_gf12 = range_weight_lut(d2_12 >> SIGMA_SQ_SHIFT_GAUSSIAN);
    wire [7:0] gr_gf13 = range_weight_lut(d2_13 >> SIGMA_SQ_SHIFT_GAUSSIAN);
    wire [7:0] gr_gf21 = range_weight_lut(d2_21 >> SIGMA_SQ_SHIFT_GAUSSIAN);
    wire [7:0] gr_gf22 = 8'd255;
    wire [7:0] gr_gf23 = range_weight_lut(d2_23 >> SIGMA_SQ_SHIFT_GAUSSIAN);
    wire [7:0] gr_gf31 = range_weight_lut(d2_31 >> SIGMA_SQ_SHIFT_GAUSSIAN);
    wire [7:0] gr_gf32 = range_weight_lut(d2_32 >> SIGMA_SQ_SHIFT_GAUSSIAN);
    wire [7:0] gr_gf33 = range_weight_lut(d2_33 >> SIGMA_SQ_SHIFT_GAUSSIAN);
    
    // 高斯滤波组合权重
    wire [11:0] w_gf11 = gs11 * gr_gf11;
    wire [11:0] w_gf12 = gs12 * gr_gf12;
    wire [11:0] w_gf13 = gs13 * gr_gf13;
    wire [11:0] w_gf21 = gs21 * gr_gf21;
    wire [11:0] w_gf22 = gs22 * gr_gf22;
    wire [11:0] w_gf23 = gs23 * gr_gf23;
    wire [11:0] w_gf31 = gs31 * gr_gf31;
    wire [11:0] w_gf32 = gs32 * gr_gf32;
    wire [11:0] w_gf33 = gs33 * gr_gf33;
    
    // *** 流水线寄存器***
    reg [11:0] w_gf11_r, w_gf12_r, w_gf13_r, w_gf21_r, w_gf22_r, w_gf23_r, w_gf31_r, w_gf32_r, w_gf33_r;
    
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            w_gf11_r <= 12'd0; w_gf12_r <= 12'd0; w_gf13_r <= 12'd0;
            w_gf21_r <= 12'd0; w_gf22_r <= 12'd0; w_gf23_r <= 12'd0;
            w_gf31_r <= 12'd0; w_gf32_r <= 12'd0; w_gf33_r <= 12'd0;
        end else begin
            w_gf11_r <= w_gf11; w_gf12_r <= w_gf12; w_gf13_r <= w_gf13;
            w_gf21_r <= w_gf21; w_gf22_r <= w_gf22; w_gf23_r <= w_gf23;
            w_gf31_r <= w_gf31; w_gf32_r <= w_gf32; w_gf33_r <= w_gf33;
        end
    end
    
    // 高斯滤波加权求和
    wire [23:0] sum_gf_wr = w_gf11_r*r11_r + w_gf12_r*r12_r + w_gf13_r*r13_r
                          + w_gf21_r*r21_r + w_gf22_r*r22_r + w_gf23_r*r23_r
                          + w_gf31_r*r31_r + w_gf32_r*r32_r + w_gf33_r*r33_r;
    
    wire [23:0] sum_gf_wg = w_gf11_r*g11_r + w_gf12_r*g12_r + w_gf13_r*g13_r
                          + w_gf21_r*g21_r + w_gf22_r*g22_r + w_gf23_r*g23_r
                          + w_gf31_r*g31_r + w_gf32_r*g32_r + w_gf33_r*g33_r;
    
    wire [23:0] sum_gf_wb = w_gf11_r*b11_r + w_gf12_r*b12_r + w_gf13_r*b13_r
                          + w_gf21_r*b21_r + w_gf22_r*b22_r + w_gf23_r*b23_r
                          + w_gf31_r*b31_r + w_gf32_r*b32_r + w_gf33_r*b33_r;
    
    wire [15:0] sum_gf_w = w_gf11_r + w_gf12_r + w_gf13_r
                         + w_gf21_r + w_gf22_r + w_gf23_r
                         + w_gf31_r + w_gf32_r + w_gf33_r;
    
    // 除法器
    // 双边滤波除法器
    wire [26:0] sum_bf_wr_scaled = sum_bf_wr[23:0] << 3;
    wire [26:0] sum_bf_wg_scaled = sum_bf_wg[23:0] << 3;
    wire [26:0] sum_bf_wb_scaled = sum_bf_wb[23:0] << 3;
    wire [20:0] sum_bf_w_ext = {5'd0, sum_bf_w};
    
    wire [26:0] quotient_bf_r, quotient_bf_g, quotient_bf_b;
    wire [20:0] remain_bf_r, remain_bf_g, remain_bf_b;
    
    div_u27_u21 u_div_bf_r (
        .clk      (clk),
        .reset    (~rst_n),
        .clken    (1'b1),
        .numer    (sum_bf_wr_scaled),
        .denom    (sum_bf_w_ext),
        .quotient (quotient_bf_r),
        .remain   (remain_bf_r)
    );
    
    div_u27_u21 u_div_bf_g (
        .clk      (clk),
        .reset    (~rst_n),
        .clken    (1'b1),
        .numer    (sum_bf_wg_scaled),
        .denom    (sum_bf_w_ext),
        .quotient (quotient_bf_g),
        .remain   (remain_bf_g)
    );
    
    div_u27_u21 u_div_bf_b (
        .clk      (clk),
        .reset    (~rst_n),
        .clken    (1'b1),
        .numer    (sum_bf_wb_scaled),
        .denom    (sum_bf_w_ext),
        .quotient (quotient_bf_b),
        .remain   (remain_bf_b)
    );
    
    // 高斯滤波除法器
    wire [26:0] sum_gf_wr_scaled = sum_gf_wr[23:0] << 3;
    wire [26:0] sum_gf_wg_scaled = sum_gf_wg[23:0] << 3;
    wire [26:0] sum_gf_wb_scaled = sum_gf_wb[23:0] << 3;
    wire [20:0] sum_gf_w_ext = {5'd0, sum_gf_w};
    
    wire [26:0] quotient_gf_r, quotient_gf_g, quotient_gf_b;
    wire [20:0] remain_gf_r, remain_gf_g, remain_gf_b;
    
    div_u27_u21 u_div_gf_r (
        .clk      (clk),
        .reset    (~rst_n),
        .clken    (1'b1),
        .numer    (sum_gf_wr_scaled),
        .denom    (sum_gf_w_ext),
        .quotient (quotient_gf_r),
        .remain   (remain_gf_r)
    );
    
    div_u27_u21 u_div_gf_g (
        .clk      (clk),
        .reset    (~rst_n),
        .clken    (1'b1),
        .numer    (sum_gf_wg_scaled),
        .denom    (sum_gf_w_ext),
        .quotient (quotient_gf_g),
        .remain   (remain_gf_g)
    );
    
    div_u27_u21 u_div_gf_b (
        .clk      (clk),
        .reset    (~rst_n),
        .clken    (1'b1),
        .numer    (sum_gf_wb_scaled),
        .denom    (sum_gf_w_ext),
        .quotient (quotient_gf_b),
        .remain   (remain_gf_b)
    );
    
    // 需要延迟1拍的中心像素数据
    reg [7:0] r22_d1, g22_d1, b22_d1;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            r22_d1 <= 8'd0;
            g22_d1 <= 8'd0;
            b22_d1 <= 8'd0;
        end else begin
            r22_d1 <= r22_r;
            g22_d1 <= g22_r;
            b22_d1 <= b22_r;
        end
    end
    
    // 提取8位结果
    wire [7:0] bf_r = (quotient_bf_r < 27'd8) ? r22_d1 : 
                      ((quotient_bf_r[26:3] > 24'd255) ? 8'd255 : quotient_bf_r[10:3]);
    wire [7:0] bf_g = (quotient_bf_g < 27'd8) ? g22_d1 : 
                      ((quotient_bf_g[26:3] > 24'd255) ? 8'd255 : quotient_bf_g[10:3]);
    wire [7:0] bf_b = (quotient_bf_b < 27'd8) ? b22_d1 : 
                      ((quotient_bf_b[26:3] > 24'd255) ? 8'd255 : quotient_bf_b[10:3]);
    
    wire [7:0] gf_r = (quotient_gf_r < 27'd8) ? r22_d1 : 
                      ((quotient_gf_r[26:3] > 24'd255) ? 8'd255 : quotient_gf_r[10:3]);
    wire [7:0] gf_g = (quotient_gf_g < 27'd8) ? g22_d1 : 
                      ((quotient_gf_g[26:3] > 24'd255) ? 8'd255 : quotient_gf_g[10:3]);
    wire [7:0] gf_b = (quotient_gf_b < 27'd8) ? b22_d1 : 
                      ((quotient_gf_b[26:3] > 24'd255) ? 8'd255 : quotient_gf_b[10:3]);
    
    // 自适应融合权重计算
    reg [7:0] fusion_alpha;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) 
            fusion_alpha <= 8'd192; // 默认75%双边
        else begin
            if(ae_gain >= 8'd80)       fusion_alpha <= 8'd64;  // 25%双边, 75%高斯 [低SNR]
            else if(ae_gain >= 8'd48)  fusion_alpha <= 8'd128; // 50%双边, 50%高斯 [中SNR]
            else if(ae_gain >= 8'd28)  fusion_alpha <= 8'd192; // 75%双边, 25%高斯 [高SNR]
            else                        fusion_alpha <= 8'd240; // 94%双边, 6%高斯  [极高SNR]
        end
    end
    reg [7:0] fusion_alpha_dly [23:0];
    integer j;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            for(j=0; j<24; j=j+1) begin
                fusion_alpha_dly[j] <= 8'd192;
            end
        end else begin
            fusion_alpha_dly[0] <= fusion_alpha;
            for(j=1; j<24; j=j+1) begin
                fusion_alpha_dly[j] <= fusion_alpha_dly[j-1];
            end
        end
    end
    
    wire [7:0] alpha_d23 = fusion_alpha_dly[23];
    wire [7:0] beta_d23 = 8'd255 - alpha_d23; // 高斯权重
    
    
    // 加权融合
    wire [15:0] fused_r_raw = alpha_d23 * bf_r + beta_d23 * gf_r;
    wire [15:0] fused_g_raw = alpha_d23 * bf_g + beta_d23 * gf_g;
    wire [15:0] fused_b_raw = alpha_d23 * bf_b + beta_d23 * gf_b;
    
    // 归一化
    wire [7:0] fused_r = (fused_r_raw + 16'd128) >> 8;
    wire [7:0] fused_g = (fused_g_raw + 16'd128) >> 8;
    wire [7:0] fused_b = (fused_b_raw + 16'd128) >> 8;
    reg [23:0] mat_vsync_dly, mat_href_dly;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            mat_vsync_dly <= 24'd0;
            mat_href_dly <= 24'd0;
        end else begin
            mat_vsync_dly <= {mat_vsync_dly[22:0], mat_vsync};
            mat_href_dly <= {mat_href_dly[22:0], mat_href};
        end
    end
    
    wire mat_vsync_d23 = mat_vsync_dly[23];
    wire mat_href_d23 = mat_href_dly[23];
    reg [26:0] en_dly;
    reg [7:0] br_dly_r [26:0];
    reg [7:0] br_dly_g [26:0];
    reg [7:0] br_dly_b [26:0];
    
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            en_dly <= 27'd0;
            for(i=0; i<27; i=i+1) begin
                br_dly_r[i] <= 8'd0;
                br_dly_g[i] <= 8'd0;
                br_dly_b[i] <= 8'd0;
            end
        end else begin
            en_dly <= {en_dly[25:0], denoise_enable};
            
            br_dly_r[0] <= in_r;
            br_dly_g[0] <= in_g;
            br_dly_b[0] <= in_b;
            for(i=1; i<27; i=i+1) begin
                br_dly_r[i] <= br_dly_r[i-1];
                br_dly_g[i] <= br_dly_g[i-1];
                br_dly_b[i] <= br_dly_b[i-1];
            end
        end
    end
    
    wire en_d26 = en_dly[26];
    wire [7:0] br_d26_r = br_dly_r[26];
    wire [7:0] br_d26_g = br_dly_g[26];
    wire [7:0] br_d26_b = br_dly_b[26];

    // 输出选择
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            out_vsync <= 1'b0; out_href <= 1'b0;
            out_r <= 8'd0; out_g <= 8'd0; out_b <= 8'd0;
        end else begin
            out_vsync <= mat_vsync_d23;
            out_href  <= mat_href_d23;
            if(en_d26) begin
                out_r <= fused_r;
                out_g <= fused_g;
                out_b <= fused_b;
            end else begin
                out_r <= br_d26_r;
                out_g <= br_d26_g;
                out_b <= br_d26_b;
            end
        end
    end

endmodule

