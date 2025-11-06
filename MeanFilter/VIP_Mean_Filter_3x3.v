`timescale 1ns/1ps

/*-----------------------------------------------------------------------
Module: VIP_Mean_Filter_3x3
3x3均值滤波模块
-----------------------------------------------------------------------*/

module VIP_Mean_Filter_3x3
#(
    parameter   [13:0]  IMG_HDISP = 1280,
    parameter   [13:0]  IMG_VDISP = 720
)
(
    // Global clock and reset
    input               clk,
    input               rst_n,

    // Enable control
    input               mean_enable,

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
    function [11:0] sum_9;
        input [7:0] v0, v1, v2, v3, v4, v5, v6, v7, v8;
        begin
            sum_9 = v0 + v1 + v2 + v3 + v4 + v5 + v6 + v7 + v8;
        end
    endfunction
    
    wire [11:0] sum_r = sum_9(r11, r12, r13, r21, r22, r23, r31, r32, r33);
    wire [11:0] sum_g = sum_9(g11, g12, g13, g21, g22, g23, g31, g32, g33);
    wire [11:0] sum_b = sum_9(b11, b12, b13, b21, b22, b23, b31, b32, b33);
    wire [20:0] mean_r_temp = sum_r * 9'd455;
    wire [20:0] mean_g_temp = sum_g * 9'd455;
    wire [20:0] mean_b_temp = sum_b * 9'd455;
    reg [20:0] mean_r_pipe1, mean_g_pipe1, mean_b_pipe1;
    reg mat_vsync_d1, mat_href_d1;
    
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            mean_r_pipe1 <= 21'd0;
            mean_g_pipe1 <= 21'd0;
            mean_b_pipe1 <= 21'd0;
            mat_vsync_d1 <= 1'b0;
            mat_href_d1 <= 1'b0;
        end else begin
            mean_r_pipe1 <= mean_r_temp;
            mean_g_pipe1 <= mean_g_temp;
            mean_b_pipe1 <= mean_b_temp;
            mat_vsync_d1 <= mat_vsync;
            mat_href_d1 <= mat_href;
        end
    end
    reg [7:0] mean_r_pipe2, mean_g_pipe2, mean_b_pipe2;
    reg mat_vsync_d2, mat_href_d2;
    
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            mean_r_pipe2 <= 8'd0;
            mean_g_pipe2 <= 8'd0;
            mean_b_pipe2 <= 8'd0;
            mat_vsync_d2 <= 1'b0;
            mat_href_d2 <= 1'b0;
        end else begin
            mean_r_pipe2 <= mean_r_pipe1[20] ? 8'd255 : mean_r_pipe1[19:12];
            mean_g_pipe2 <= mean_g_pipe1[20] ? 8'd255 : mean_g_pipe1[19:12];
            mean_b_pipe2 <= mean_b_pipe1[20] ? 8'd255 : mean_b_pipe1[19:12];
            mat_vsync_d2 <= mat_vsync_d1;
            mat_href_d2 <= mat_href_d1;
        end
    end
    reg [3:0] en_dly;
    reg [7:0] br_dly_r [3:0];  // bypass R 延迟链
    reg [7:0] br_dly_g [3:0];  // bypass G 延迟链
    reg [7:0] br_dly_b [3:0];  // bypass B 延迟链
    
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            en_dly <= 4'd0;
            for(i=0; i<4; i=i+1) begin
                br_dly_r[i] <= 8'd0;
                br_dly_g[i] <= 8'd0;
                br_dly_b[i] <= 8'd0;
            end
        end else begin
            // enable延迟链
            en_dly <= {en_dly[2:0], mean_enable};
            br_dly_r[0] <= in_r;
            br_dly_g[0] <= in_g;
            br_dly_b[0] <= in_b;
            for(i=1; i<4; i=i+1) begin
                br_dly_r[i] <= br_dly_r[i-1];
                br_dly_g[i] <= br_dly_g[i-1];
                br_dly_b[i] <= br_dly_b[i-1];
            end
        end
    end
    
    wire en_d4 = en_dly[3];
    wire [7:0] br_d4_r = br_dly_r[3];
    wire [7:0] br_d4_g = br_dly_g[3];
    wire [7:0] br_d4_b = br_dly_b[3];
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            out_vsync <= 1'b0;
            out_href <= 1'b0;
            out_r <= 8'd0;
            out_g <= 8'd0;
            out_b <= 8'd0;
        end else begin
            out_vsync <= mat_vsync_d2;
            out_href <= mat_href_d2;
            if(en_d4) begin
                out_r <= mean_r_pipe2;
                out_g <= mean_g_pipe2;
                out_b <= mean_b_pipe2;
            end else begin
                out_r <= br_d4_r;
                out_g <= br_d4_g;
                out_b <= br_d4_b;
            end
        end
    end

endmodule

