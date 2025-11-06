`timescale 1ns / 1ps
//==========================================================================
// VIP_Sharpening.v 
 图像锐化+降噪模块（4级流水线）
//==========================================================================

module VIP_Sharpening #(
    parameter IMG_HDISP = 1280,
    parameter IMG_VDISP = 720
)(
    input wire          clk,
    input wire          rst_n,
    
    // 控制信号
    input wire          sharpen_enable,
    input wire [3:0]    sharpen_level,
    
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

// Stage 1: 3像素移位寄存器
reg [7:0] p0_r, p1_r, p2_r;
reg [7:0] p0_g, p1_g, p2_g;
reg [7:0] p0_b, p1_b, p2_b;
reg [2:0] valid_cnt;  
reg vsync_d1, href_d1;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        p0_r <= 8'd0; p1_r <= 8'd0; p2_r <= 8'd0;
        p0_g <= 8'd0; p1_g <= 8'd0; p2_g <= 8'd0;
        p0_b <= 8'd0; p1_b <= 8'd0; p2_b <= 8'd0;
        valid_cnt <= 3'd0;
        vsync_d1 <= 1'b0;
        href_d1 <= 1'b0;
    end else begin
        vsync_d1 <= in_vsync;
        href_d1 <= in_href;
        
        if (in_href) begin
            p0_r <= p1_r; p1_r <= p2_r; p2_r <= in_r;
            p0_g <= p1_g; p1_g <= p2_g; p2_g <= in_g;
            p0_b <= p1_b; p1_b <= p2_b; p2_b <= in_b;
            if (valid_cnt < 3'd5)
                valid_cnt <= valid_cnt + 3'd1;
        end else begin
            valid_cnt <= 3'd0;  
        end
    end
end

// Stage 2: 高通滤波计算
reg signed [10:0] hpf_r, hpf_g, hpf_b;
reg [7:0] center_r, center_g, center_b;
reg [2:0] valid_d1;
reg vsync_d2, href_d2;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        hpf_r <= 11'sd0;
        hpf_g <= 11'sd0;
        hpf_b <= 11'sd0;
        center_r <= 8'd0;
        center_g <= 8'd0;
        center_b <= 8'd0;
        valid_d1 <= 3'd0;
        vsync_d2 <= 1'b0;
        href_d2 <= 1'b0;
    end else begin
        vsync_d2 <= vsync_d1;
        href_d2 <= href_d1;
        valid_d1 <= valid_cnt;
        
        center_r <= p1_r;
        center_g <= p1_g;
        center_b <= p1_b;
        
        if (href_d1 && valid_cnt >= 3'd3) begin
            // HPF = center×2 - left - right
            hpf_r <= ({2'b0, p1_r, 1'b0}) - {2'b0, p0_r} - {2'b0, p2_r};
            hpf_g <= ({2'b0, p1_g, 1'b0}) - {2'b0, p0_g} - {2'b0, p2_g};
            hpf_b <= ({2'b0, p1_b, 1'b0}) - {2'b0, p0_b} - {2'b0, p2_b};
        end else begin
            hpf_r <= 11'sd0;
            hpf_g <= 11'sd0;
            hpf_b <= 11'sd0;
        end
    end
end

// Stage 3: 锐化应用
reg signed [14:0] sharp_r, sharp_g, sharp_b;
reg signed [10:0] result_r, result_g, result_b;
reg [7:0] sharp_r_out, sharp_g_out, sharp_b_out;
reg [2:0] valid_d2;
reg vsync_d3, href_d3;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        sharp_r <= 15'sd0;
        sharp_g <= 15'sd0;
        sharp_b <= 15'sd0;
        result_r <= 11'sd0;
        result_g <= 11'sd0;
        result_b <= 11'sd0;
        sharp_r_out <= 8'd0;
        sharp_g_out <= 8'd0;
        sharp_b_out <= 8'd0;
        valid_d2 <= 3'd0;
        vsync_d3 <= 1'b0;
        href_d3 <= 1'b0;
    end else begin
        vsync_d3 <= vsync_d2;
        href_d3 <= href_d2;
        valid_d2 <= valid_d1;
        
        if (sharpen_enable && href_d2 && valid_d1 >= 3'd3) begin
            sharp_r <= hpf_r * $signed({11'd0, sharpen_level});
            sharp_g <= hpf_g * $signed({11'd0, sharpen_level});
            sharp_b <= hpf_b * $signed({11'd0, sharpen_level});
            result_r <= $signed({3'b0, center_r}) + (sharp_r >>> 2);
            result_g <= $signed({3'b0, center_g}) + (sharp_g >>> 2);
            result_b <= $signed({3'b0, center_b}) + (sharp_b >>> 2);
            if (result_r < 0)
                sharp_r_out <= 8'd0;
            else if (result_r > 255)
                sharp_r_out <= 8'd255;
            else
                sharp_r_out <= result_r[7:0];
            
            if (result_g < 0)
                sharp_g_out <= 8'd0;
            else if (result_g > 255)
                sharp_g_out <= 8'd255;
            else
                sharp_g_out <= result_g[7:0];
            
            if (result_b < 0)
                sharp_b_out <= 8'd0;
            else if (result_b > 255)
                sharp_b_out <= 8'd255;
            else
                sharp_b_out <= result_b[7:0];
        end else begin
            sharp_r_out <= center_r;
            sharp_g_out <= center_g;
            sharp_b_out <= center_b;
        end
    end
end

// Stage 4: 选择性降噪
reg [7:0] d0_r, d1_r, d2_r;
reg [7:0] d0_g, d1_g, d2_g;
reg [7:0] d0_b, d1_b, d2_b;
reg [8:0] diff_r, diff_g;  

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_r <= 8'd0;
        out_g <= 8'd0;
        out_b <= 8'd0;
        out_vsync <= 1'b0;
        out_href <= 1'b0;
        d0_r <= 8'd0; d1_r <= 8'd0; d2_r <= 8'd0;
        d0_g <= 8'd0; d1_g <= 8'd0; d2_g <= 8'd0;
        d0_b <= 8'd0; d1_b <= 8'd0; d2_b <= 8'd0;
        diff_r <= 9'd0; diff_g <= 9'd0;
    end else begin
        out_vsync <= vsync_d3;
        out_href <= href_d3;
        
        if (href_d3) begin
            d0_r <= d1_r; d1_r <= d2_r; d2_r <= sharp_r_out;
            d0_g <= d1_g; d1_g <= d2_g; d2_g <= sharp_g_out;
            d0_b <= d1_b; d1_b <= d2_b; d2_b <= sharp_b_out;
            diff_r <= (d0_r > d2_r) ? (d0_r - d2_r) : (d2_r - d0_r);
            diff_g <= (d0_g > d2_g) ? (d0_g - d2_g) : (d2_g - d0_g);
            if (sharpen_enable && valid_d2 >= 3'd5) begin
                if (diff_r < 9'd12 && diff_g < 9'd12) begin
                    out_r <= (d0_r + d1_r + d2_r) / 3;
                    out_g <= (d0_g + d1_g + d2_g) / 3;
                    out_b <= (d0_b + d1_b + d2_b) / 3;
                end else begin
                    out_r <= d1_r;
                    out_g <= d1_g;
                    out_b <= d1_b;
                end
            end else begin
                out_r <= d1_r;
                out_g <= d1_g;
                out_b <= d1_b;
            end
        end
    end
end

endmodule
