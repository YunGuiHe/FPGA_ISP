`timescale 1ns/1ps

/*-----------------------------------------------------------------------
Module: VIP_RGB_Defect_Correction
RGB域坏点校正模块
-----------------------------------------------------------------------*/

module VIP_RGB_Defect_Correction
#(
    parameter   [13:0]  IMG_HDISP = 1280,
    parameter   [13:0]  IMG_VDISP = 720,
    parameter   [7:0]   THRESHOLD = 8'd80   
)
(
    // Global clock and reset
    input               clk,
    input               rst_n,

    // Enable control
    input               defect_enable,

    // Input RGB data
    input               in_vsync,
    input               in_href,
    input       [7:0]   in_r,
    input       [7:0]   in_g,
    input       [7:0]   in_b,

    // Output corrected RGB data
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
    wire [7:0] r11, r12, r13, r21, r22, r23, r31, r32, r33;
    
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
    wire [7:0] g11, g12, g13, g21, g22, g23, g31, g32, g33;
    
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
    wire [7:0] b11, b12, b13, b21, b22, b23, b31, b32, b33;
    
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

    // RGB坏点检测与修复核心 
    function [15:0] compare_swap;
        input [7:0] a, b;
        begin
            if (a < b)
                compare_swap = {b, a};
            else
                compare_swap = {a, b};
        end
    endfunction
    
    // 从8个值中找中值（排除中心像素p22）
    function [7:0] median_8;
        input [7:0] v0, v1, v2, v3, v4, v5, v6, v7;
        reg [7:0] s0, s1, s2, s3, s4, s5, s6, s7;
        reg [15:0] swap;
        begin
            // 初始化
            s0 = v0; s1 = v1; s2 = v2; s3 = v3;
            s4 = v4; s5 = v5; s6 = v6; s7 = v7;
            
            // 第一轮：4组两两比较
            swap = compare_swap(s0, s1); s0 = swap[7:0]; s1 = swap[15:8];
            swap = compare_swap(s2, s3); s2 = swap[7:0]; s3 = swap[15:8];
            swap = compare_swap(s4, s5); s4 = swap[7:0]; s5 = swap[15:8];
            swap = compare_swap(s6, s7); s6 = swap[7:0]; s7 = swap[15:8];
            
            // 第二轮：组间比较
            swap = compare_swap(s0, s2); s0 = swap[7:0]; s2 = swap[15:8];
            swap = compare_swap(s1, s3); s1 = swap[7:0]; s3 = swap[15:8];
            swap = compare_swap(s4, s6); s4 = swap[7:0]; s6 = swap[15:8];
            swap = compare_swap(s5, s7); s5 = swap[7:0]; s7 = swap[15:8];
            
            // 第三轮：进一步排序
            swap = compare_swap(s0, s4); s0 = swap[7:0]; s4 = swap[15:8];
            swap = compare_swap(s1, s5); s1 = swap[7:0]; s5 = swap[15:8];
            swap = compare_swap(s2, s6); s2 = swap[7:0]; s6 = swap[15:8];
            swap = compare_swap(s3, s7); s3 = swap[7:0]; s7 = swap[15:8];
            
            // 第四轮：精细调整
            swap = compare_swap(s2, s4); s2 = swap[7:0]; s4 = swap[15:8];
            swap = compare_swap(s3, s5); s3 = swap[7:0]; s5 = swap[15:8];
            swap = compare_swap(s3, s4); s3 = swap[7:0]; s4 = swap[15:8];
            
            // s3和s4是中间两个值，取平均
            median_8 = (s3 + s4) >> 1;
        end
    endfunction
    
    // 绝对值差
    function [7:0] abs_diff;
        input [7:0] a, b;
        begin
            if (a > b)
                abs_diff = a - b;
            else
                abs_diff = b - a;
        end
    endfunction
    
    // R通道坏点检测
    wire [7:0] median_r = median_8(r11, r12, r13, r21, r23, r31, r32, r33);
    wire is_defect_r = (abs_diff(r22, median_r) > THRESHOLD);
    wire [7:0] corrected_r = is_defect_r ? median_r : r22;
    
    // G通道坏点检测
    wire [7:0] median_g = median_8(g11, g12, g13, g21, g23, g31, g32, g33);
    wire is_defect_g = (abs_diff(g22, median_g) > THRESHOLD);
    wire [7:0] corrected_g = is_defect_g ? median_g : g22;
    
    // B通道坏点检测
    wire [7:0] median_b = median_8(b11, b12, b13, b21, b23, b31, b32, b33);
    wire is_defect_b = (abs_diff(b22, median_b) > THRESHOLD);
    wire [7:0] corrected_b = is_defect_b ? median_b : b22;

    // 控制信号与旁路对齐
    
    // 延迟链：对齐到4拍总延迟
    reg [2:0] en_dly;           
    reg [7:0] bypass_r_dly [2:0];  
    reg [7:0] bypass_g_dly [2:0];
    reg [7:0] bypass_b_dly [2:0];
    
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            en_dly <= 3'd0;
            for(i=0; i<3; i=i+1) begin
                bypass_r_dly[i] <= 8'd0;
                bypass_g_dly[i] <= 8'd0;
                bypass_b_dly[i] <= 8'd0;
            end
        end else begin
            en_dly <= {en_dly[1:0], defect_enable}; 
            bypass_r_dly[0] <= in_r;
            bypass_g_dly[0] <= in_g;
            bypass_b_dly[0] <= in_b;
            for(i=1; i<3; i=i+1) begin
                bypass_r_dly[i] <= bypass_r_dly[i-1];
                bypass_g_dly[i] <= bypass_g_dly[i-1];
                bypass_b_dly[i] <= bypass_b_dly[i-1];
            end
        end
    end
    
    wire en_d3 = en_dly[2];
    wire [7:0] bypass_r_d3 = bypass_r_dly[2];
    wire [7:0] bypass_g_d3 = bypass_g_dly[2];
    wire [7:0] bypass_b_d3 = bypass_b_dly[2];

    // 输出选择
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            out_vsync <= 1'b0;
            out_href <= 1'b0;
            out_r <= 8'd0;
            out_g <= 8'd0;
            out_b <= 8'd0;
        end else begin 
            out_vsync <= mat_vsync;
            out_href <= mat_href; 
            if(en_d3) begin 
                out_r <= corrected_r;
                out_g <= corrected_g;
                out_b <= corrected_b;
            end else begin
                out_r <= bypass_r_d3;
                out_g <= bypass_g_d3;
                out_b <= bypass_b_d3;
            end
        end
    end

endmodule

