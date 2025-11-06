`timescale 1ns/1ps

/*-----------------------------------------------------------------------
Module: VIP_Bilateral_Denoise
双边滤波降噪模块
-----------------------------------------------------------------------*/

module VIP_Bilateral_Denoise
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

    // AE gain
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

    // 标准双边滤波
    // 1. 空间高斯权重
    wire [3:0] gs11=4'd1, gs12=4'd2, gs13=4'd1;
    wire [3:0] gs21=4'd2, gs22=4'd4, gs23=4'd2;
    wire [3:0] gs31=4'd1, gs32=4'd2, gs33=4'd1;
    // 2. 范围权重 
    // σ参数
    reg [7:0] sigma_sq_shift;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) 
            sigma_sq_shift <= 8'd8; // 默认σ≈10 (2σ²=200, shift=8)
        else begin
            if(ae_gain >= 8'd80)       sigma_sq_shift <= 8'd9;  // σ≈16
            else if(ae_gain >= 8'd48)  sigma_sq_shift <= 8'd8;  // σ≈12
            else if(ae_gain >= 8'd28)  sigma_sq_shift <= 8'd8;  // σ≈10
            else                        sigma_sq_shift <= 8'd7;  // σ≈8 
        end
    end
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
    
    // 3. 范围权重LUT
    function [7:0] range_weight_lut;
        input [7:0] d_norm; 
        begin
            case(d_norm)
                8'd0:    range_weight_lut = 8'd255; // exp(0) = 1.000
                8'd1:    range_weight_lut = 8'd94;  // exp(-1) ≈ 0.368
                8'd2:    range_weight_lut = 8'd34;  // exp(-2) ≈ 0.135
                8'd3:    range_weight_lut = 8'd13;  // exp(-3) ≈ 0.050
                8'd4:    range_weight_lut = 8'd5;   // exp(-4) ≈ 0.018
                8'd5:    range_weight_lut = 8'd2;   // exp(-5) ≈ 0.007
                8'd6:    range_weight_lut = 8'd2;   // exp(-6) ≈ 0.002 
                8'd7:    range_weight_lut = 8'd2;   // exp(-7) ≈ 0.001 
                default: range_weight_lut = 8'd2;   // exp(-8+) ≈ 0
            endcase
        end
    endfunction
    wire [7:0] gr11 = range_weight_lut(d2_11 >> sigma_sq_shift);
    wire [7:0] gr12 = range_weight_lut(d2_12 >> sigma_sq_shift);
    wire [7:0] gr13 = range_weight_lut(d2_13 >> sigma_sq_shift);
    wire [7:0] gr21 = range_weight_lut(d2_21 >> sigma_sq_shift);
    wire [7:0] gr22 = 8'd255; 
    wire [7:0] gr23 = range_weight_lut(d2_23 >> sigma_sq_shift);
    wire [7:0] gr31 = range_weight_lut(d2_31 >> sigma_sq_shift);
    wire [7:0] gr32 = range_weight_lut(d2_32 >> sigma_sq_shift);
    wire [7:0] gr33 = range_weight_lut(d2_33 >> sigma_sq_shift);
    
    // 4. 组合权重
    wire [11:0] w11 = gs11 * gr11;
    wire [11:0] w12 = gs12 * gr12;
    wire [11:0] w13 = gs13 * gr13;
    wire [11:0] w21 = gs21 * gr21;
    wire [11:0] w22 = gs22 * gr22;
    wire [11:0] w23 = gs23 * gr23;
    wire [11:0] w31 = gs31 * gr31;
    wire [11:0] w32 = gs32 * gr32;
    wire [11:0] w33 = gs33 * gr33;
    
    // 5. 加权求和 Σ(W × RGB) 
    wire [23:0] sum_wr = w11*r11 + w12*r12 + w13*r13
                       + w21*r21 + w22*r22 + w23*r23
                       + w31*r31 + w32*r32 + w33*r33;
    
    wire [23:0] sum_wg = w11*g11 + w12*g12 + w13*g13
                       + w21*g21 + w22*g22 + w23*g23
                       + w31*g31 + w32*g32 + w33*g33;
    
    wire [23:0] sum_wb = w11*b11 + w12*b12 + w13*b13
                       + w21*b21 + w22*b22 + w23*b23
                       + w31*b31 + w32*b32 + w33*b33;
    
    // 6. 权重和
    wire [15:0] sum_w = w11 + w12 + w13
                      + w21 + w22 + w23
                      + w31 + w32 + w33;
    
    // 7. 归一化
    wire [26:0] sum_wr_scaled = sum_wr[23:0] << 3;  // Q24 << 3 = Q27
    wire [26:0] sum_wg_scaled = sum_wg[23:0] << 3;  
    wire [26:0] sum_wb_scaled = sum_wb[23:0] << 3;  
    wire [20:0] sum_w_ext = {5'd0, sum_w};  // Q12 -> 21bit
    wire [26:0] quotient_r, quotient_g, quotient_b;
    wire [20:0] remain_r, remain_g, remain_b;  // 余数不使用
    div_u27_u21 u_div_r (
        .clk      (clk),
        .reset    (~rst_n),      // IP使用高电平复位
        .clken    (1'b1),        // 始终使能
        .numer    (sum_wr_scaled),
        .denom    (sum_w_ext),
        .quotient (quotient_r),
        .remain   (remain_r)
    );
    
    // G通道除法器
    div_u27_u21 u_div_g (
        .clk      (clk),
        .reset    (~rst_n),
        .clken    (1'b1),
        .numer    (sum_wg_scaled),
        .denom    (sum_w_ext),
        .quotient (quotient_g),
        .remain   (remain_g)
    );
    
    // B通道除法器
    div_u27_u21 u_div_b (
        .clk      (clk),
        .reset    (~rst_n),
        .clken    (1'b1),
        .numer    (sum_wb_scaled),
        .denom    (sum_w_ext),
        .quotient (quotient_b),
        .remain   (remain_b)
    );
    
    wire [7:0] bf_r = (quotient_r < 27'd8) ? r22 : 
                      ((quotient_r[26:3] > 24'd255) ? 8'd255 : quotient_r[10:3]);
    wire [7:0] bf_g = (quotient_g < 27'd8) ? g22 : 
                      ((quotient_g[26:3] > 24'd255) ? 8'd255 : quotient_g[10:3]);
    wire [7:0] bf_b = (quotient_b < 27'd8) ? b22 : 
                      ((quotient_b[26:3] > 24'd255) ? 8'd255 : quotient_b[10:3]);
    reg [22:0] mat_vsync_dly, mat_href_dly;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            mat_vsync_dly <= 23'd0;
            mat_href_dly <= 23'd0;
        end else begin
            mat_vsync_dly <= {mat_vsync_dly[21:0], mat_vsync};
            mat_href_dly <= {mat_href_dly[21:0], mat_href};
        end
    end
    
    wire mat_vsync_d23 = mat_vsync_dly[22];
    wire mat_href_d23 = mat_href_dly[22];
    reg [24:0] en_dly;
    reg [7:0] br_dly_r [24:0]; // bypass R
    reg [7:0] br_dly_g [24:0]; // bypass G 
    reg [7:0] br_dly_b [24:0]; // bypass B 
    
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            en_dly <= 25'd0;
            for(i=0; i<25; i=i+1) begin
                br_dly_r[i] <= 8'd0;
                br_dly_g[i] <= 8'd0;
                br_dly_b[i] <= 8'd0;
            end
        end else begin
            en_dly <= {en_dly[23:0], denoise_enable};
            br_dly_r[0] <= in_r;
            br_dly_g[0] <= in_g;
            br_dly_b[0] <= in_b;
            for(i=1; i<25; i=i+1) begin
                br_dly_r[i] <= br_dly_r[i-1];
                br_dly_g[i] <= br_dly_g[i-1];
                br_dly_b[i] <= br_dly_b[i-1];
            end
        end
    end
    
    wire en_d25 = en_dly[24];
    wire [7:0] br_d25_r = br_dly_r[24];
    wire [7:0] br_d25_g = br_dly_g[24];
    wire [7:0] br_d25_b = br_dly_b[24];
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            out_vsync <= 1'b0; out_href <= 1'b0;
            out_r <= 8'd0; out_g <= 8'd0; out_b <= 8'd0;
        end else begin
            out_vsync <= mat_vsync_d23;  
            out_href  <= mat_href_d23;
            if(en_d25) begin   
                out_r <= bf_r;
                out_g <= bf_g;
                out_b <= bf_b;
            end else begin
                out_r <= br_d25_r;
                out_g <= br_d25_g;
                out_b <= br_d25_b;
            end
        end
    end

endmodule
