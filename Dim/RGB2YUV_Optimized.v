`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: RGB2YUV_Optimized
RGB到YUV转换模块
//////////////////////////////////////////////////////////////////////////////////

module RGB2YUV_Optimized (
    input wire clk,
    input wire rst_n,
    
    // RGB输入
    input wire [7:0] rgb_r,
    input wire [7:0] rgb_g,
    input wire [7:0] rgb_b,
    input wire rgb_valid,
    input wire rgb_vsync,
    
    // YUV输出 
    output reg [7:0] yuv_y,
    output reg yuv_valid,
    output reg yuv_vsync
);

    // Stage 1: 乘法运算 (使用DSP)
    reg [15:0] r_mult, g_mult, b_mult;
    reg valid_s1, vsync_s1;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_mult <= 0;
            g_mult <= 0;
            b_mult <= 0;
            valid_s1 <= 0;
            vsync_s1 <= 0;
        end else begin
            r_mult <= rgb_r * 77;   // 0.299 * 256 ≈ 77
            g_mult <= rgb_g * 150;  // 0.587 * 256 ≈ 150
            b_mult <= rgb_b * 29;   // 0.114 * 256 ≈ 29
            valid_s1 <= rgb_valid;
            vsync_s1 <= rgb_vsync;
        end
    end
    // Stage 2: 加法运算
    reg [17:0] y_sum;
    reg valid_s2, vsync_s2;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            y_sum <= 0;
            valid_s2 <= 0;
            vsync_s2 <= 0;
        end else begin
            y_sum <= r_mult + g_mult + b_mult;
            valid_s2 <= valid_s1;
            vsync_s2 <= vsync_s1;
        end
    end
    // Stage 3: 移位和限幅
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            yuv_y <= 0;
            yuv_valid <= 0;
            yuv_vsync <= 0;
        end else begin
            if (y_sum[17:8] > 255) begin
                yuv_y <= 255;
            end else begin
                yuv_y <= y_sum[15:8];
            end
            yuv_valid <= valid_s2;
            yuv_vsync <= vsync_s2;
        end
    end

endmodule

