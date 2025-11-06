`timescale 1ns / 1ps
//==========================================================================
// VIP_Gamma.v 
自适应Gamma校正模块
//==========================================================================

module VIP_Gamma #(
    parameter IMG_HDISP = 1280,
    parameter IMG_VDISP = 720
)(
    input wire          clk,
    input wire          rst_n,
    
    // 控制信号
    input wire          gamma_enable,
    input wire [3:0]    gamma_value,    
    
    // 输入图像数据
    input wire          in_vsync,
    input wire          in_href,
    input wire [7:0]    in_r,
    input wire [7:0]    in_g,
    input wire [7:0]    in_b,
    
    // 输出图像数据
    output reg          out_vsync,
    output reg          out_href,
    output reg [7:0]    out_r,
    output reg [7:0]    out_g,
    output reg [7:0]    out_b
);


function [7:0] gamma_lut;
    input [7:0] pixel_in;
    input [3:0] gamma_sel;
    reg [15:0] temp;
    reg [7:0] result;
    begin
        case (gamma_sel)
            4'd0: begin  
                if (pixel_in < 32)
                    result = pixel_in * 3;
                else if (pixel_in < 64)
                    result = 96 + ((pixel_in - 32) << 1);
                else if (pixel_in < 128)
                    result = 160 + ((pixel_in - 64) >> 1);
                else
                    result = 192 + ((pixel_in - 128) >> 2);
            end
            
            4'd1: begin 
                if (pixel_in < 64)
                    result = (pixel_in << 1) + (pixel_in >> 1);
                else if (pixel_in < 128)
                    result = 160 + ((pixel_in - 64) >> 1);
                else
                    result = 192 + ((pixel_in - 128) >> 2);
            end
            
            4'd2: begin 
                if (pixel_in < 64)
                    result = (pixel_in << 1);
                else if (pixel_in < 128)
                    result = 128 + ((pixel_in - 64) >> 1);
                else
                    result = 160 + ((pixel_in - 128) >> 2);
            end
            
            4'd3: begin 
                if (pixel_in < 64)
                    result = pixel_in + (pixel_in >> 1);
                else if (pixel_in < 128)
                    result = 96 + ((pixel_in - 64) >> 1);
                else
                    result = 128 + ((pixel_in - 128) >> 1);
            end
            
            4'd4: begin 
                if (pixel_in < 128)
                    result = pixel_in + (pixel_in >> 2);
                else
                    result = 160 + ((pixel_in - 128) >> 1);
            end
            
            4'd5: begin 
                if (pixel_in < 128)
                    result = pixel_in + (pixel_in >> 3);
                else
                    result = 144 + ((pixel_in - 128) >> 1);
            end
            
            4'd6: begin 
                result = pixel_in;
            end
            
            4'd7: begin 
                if (pixel_in < 128)
                    result = pixel_in - (pixel_in >> 4);
                else
                    result = 120 + ((pixel_in - 128) >> 1);
            end
            
            4'd8: begin
                if (pixel_in < 128)
                    result = pixel_in - (pixel_in >> 3);
                else
                    result = 112 + ((pixel_in - 128) >> 1);
            end
            
            4'd9: begin 
                if (pixel_in < 128)
                    result = pixel_in - (pixel_in >> 2);
                else
                    result = 96 + ((pixel_in - 128) >> 1);
            end
            
            4'd10: begin 
                if (pixel_in < 128)
                    result = (pixel_in >> 1) + (pixel_in >> 2);
                else
                    result = 96 + ((pixel_in - 128) >> 2);
            end
            
            4'd11: begin
                if (pixel_in < 128)
                    result = (pixel_in >> 1) + (pixel_in >> 3);
                else
                    result = 80 + ((pixel_in - 128) >> 2);
            end
            
            4'd12: begin 
                if (pixel_in < 128)
                    result = pixel_in >> 1;
                else
                    result = 64 + ((pixel_in - 128) >> 2);
            end
            
            4'd13: begin
                if (pixel_in < 128)
                    result = (pixel_in >> 1) - (pixel_in >> 4);
                else
                    result = 56 + ((pixel_in - 128) >> 3);
            end
            
            4'd14: begin 
                if (pixel_in < 128)
                    result = (pixel_in >> 1) - (pixel_in >> 3);
                else
                    result = 48 + ((pixel_in - 128) >> 3);
            end
            
            4'd15: begin  
                if (pixel_in < 128)
                    result = (pixel_in >> 1) - (pixel_in >> 2);
                else
                    result = 32 + ((pixel_in - 128) >> 3);
            end
            
            default: result = pixel_in;
        endcase
        
        gamma_lut = result;
    end
endfunction
// Stage 1: 同步输入
reg [7:0] r_d1, g_d1, b_d1;
reg vsync_d1, href_d1;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        r_d1 <= 8'd0;
        g_d1 <= 8'd0;
        b_d1 <= 8'd0;
        vsync_d1 <= 1'b0;
        href_d1 <= 1'b0;
    end else begin
        r_d1 <= in_r;
        g_d1 <= in_g;
        b_d1 <= in_b;
        vsync_d1 <= in_vsync;
        href_d1 <= in_href;
    end
end
// Stage 2: Gamma校正
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_r <= 8'd0;
        out_g <= 8'd0;
        out_b <= 8'd0;
        out_vsync <= 1'b0;
        out_href <= 1'b0;
    end else begin
        out_vsync <= vsync_d1;
        out_href <= href_d1;
        
        if (gamma_enable && href_d1) begin
            out_r <= gamma_lut(r_d1, gamma_value);
            out_g <= gamma_lut(g_d1, gamma_value);
            out_b <= gamma_lut(b_d1, gamma_value);
        end else begin
            out_r <= r_d1;
            out_g <= g_d1;
            out_b <= b_d1;
        end
    end
end

endmodule
