`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: RGB2HSV_Correct
RGB到HSV颜色空间转换模块
//////////////////////////////////////////////////////////////////////////////////

module RGB2HSV_Correct (
    input wire clk,
    input wire rst_n,
    // RGB输入
    input wire [7:0] rgb_r,
    input wire [7:0] rgb_g,
    input wire [7:0] rgb_b,
    input wire rgb_valid,
    input wire rgb_vsync,
    // HSV输出
    output reg [7:0] hsv_h,
    output reg [7:0] hsv_s,
    output reg [7:0] hsv_v,
    output reg hsv_valid,
    output reg hsv_vsync
);
    // Stage 1: 计算max和min
    reg [7:0] r_s1, g_s1, b_s1;
    reg [7:0] max_s1, min_s1;
    reg valid_s1, vsync_s1;  
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_s1 <= 0;
            g_s1 <= 0;
            b_s1 <= 0;
            max_s1 <= 0;
            min_s1 <= 0;
            valid_s1 <= 0;
            vsync_s1 <= 0;
        end else begin
            r_s1 <= rgb_r;
            g_s1 <= rgb_g;
            b_s1 <= rgb_b;
            valid_s1 <= rgb_valid;
            vsync_s1 <= rgb_vsync;
            
            // 计算max (V值)
            if (rgb_r >= rgb_g && rgb_r >= rgb_b) begin
                max_s1 <= rgb_r;
            end else if (rgb_g >= rgb_r && rgb_g >= rgb_b) begin
                max_s1 <= rgb_g;
            end else begin
                max_s1 <= rgb_b;
            end
            
            // 计算min
            if (rgb_r <= rgb_g && rgb_r <= rgb_b) begin
                min_s1 <= rgb_r;
            end else if (rgb_g <= rgb_r && rgb_g <= rgb_b) begin
                min_s1 <= rgb_g;
            end else begin
                min_s1 <= rgb_b;
            end
        end
    end
    function [7:0] calculate_saturation;
        input [7:0] max_val;
        input [7:0] min_val;
        reg [7:0] delta;
        reg [15:0] temp;
        begin
            delta = max_val - min_val;
            
            if (max_val < 8) begin  
                calculate_saturation = 0;
            end else if (max_val > 200) begin
                calculate_saturation = delta;
            end else if (max_val > 128) begin
                temp = delta + (delta >> 2);
                if (temp > 255)
                    calculate_saturation = 255;
                else
                    calculate_saturation = temp[7:0];
            end else begin
                temp = delta << 1;
                if (temp > 255)
                    calculate_saturation = 255;
                else
                    calculate_saturation = temp[7:0];
            end
        end
    endfunction
    
    reg [7:0] delta_s2;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            hsv_h <= 0;
            hsv_s <= 0;
            hsv_v <= 0;
            hsv_valid <= 0;
            hsv_vsync <= 0;
            delta_s2 <= 0;
        end else begin
            hsv_v <= max_s1;  // V = max
            hsv_valid <= valid_s1;
            hsv_vsync <= vsync_s1;
            
            delta_s2 <= max_s1 - min_s1;
            hsv_s <= calculate_saturation(max_s1, min_s1); 
            if (delta_s2 == 0) begin
                hsv_h <= 0; 
            end else if (max_s1 == r_s1) begin
                // 红色区域
                hsv_h <= 0;  
            end else if (max_s1 == g_s1) begin
                // 绿色区域
                hsv_h <= 85; 
            end else begin
                // 蓝色区域
                hsv_h <= 170;  
            end
        end
    end

endmodule

