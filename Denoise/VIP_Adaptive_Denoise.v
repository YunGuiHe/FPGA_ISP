`timescale 1ns/1ps

/*-----------------------------------------------------------------------
Module: VIP_Adaptive_Denoise (简化版 - 解决综合卡顿问题)
自适应消噪模块
-----------------------------------------------------------------------*/

module VIP_Adaptive_Denoise
#(
    parameter   [13:0]  IMG_HDISP = 1280,       // Image width
    parameter   [13:0]  IMG_VDISP = 720         // Image height
)
(
    // Global clock and reset
    input               clk,                    // Pixel clock
    input               rst_n,                  // Reset (active low)
    
    // Enable control
    input               denoise_enable,         // 1=启用消噪, 0=旁路
    
    // AE Gain input (新增：用于自适应滤波强度)
    input       [7:0]   ae_gain,                // AE增益 (16=1x, 32=2x, 64=4x, 128=8x)
    
    // Input image data
    input               in_vsync,               // Vertical sync
    input               in_href,                // Horizontal valid
    input       [7:0]   in_r,                   // Red channel
    input       [7:0]   in_g,                   // Green channel
    input       [7:0]   in_b,                   // Blue channel
    
    // Output image data (消噪后)
    output reg          out_vsync,              // Vertical sync
    output reg          out_href,               // Horizontal valid
    output reg  [7:0]   out_r,                  // Red channel (denoised)
    output reg  [7:0]   out_g,                  // Green channel (denoised)
    output reg  [7:0]   out_b                   // Blue channel (denoised)
);
// Stage 1: 计算亮度
reg [9:0] luma;  // 亮度 Y = (R + 2G + B) / 4
reg [7:0] stage1_r, stage1_g, stage1_b;
reg stage1_vsync, stage1_href;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        luma <= 10'd0;
        stage1_r <= 8'd0;
        stage1_g <= 8'd0;
        stage1_b <= 8'd0;
        stage1_vsync <= 1'b0;
        stage1_href <= 1'b0;
    end else begin
        // 计算亮度: Y = (R + 2G + B) / 4
        luma <= (in_r + {in_g, 1'b0} + in_b) >> 2;
        stage1_r <= in_r;
        stage1_g <= in_g;
        stage1_b <= in_b;
        stage1_vsync <= in_vsync;
        stage1_href <= in_href;
    end
end
// Stage 2: 根据亮度选择滤波系数
reg [7:0] alpha;  // 滤波系数
reg [7:0] stage2_r, stage2_g, stage2_b;
reg stage2_vsync, stage2_href;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        alpha <= 8'd0;
        stage2_r <= 8'd0;
        stage2_g <= 8'd0;
        stage2_b <= 8'd0;
        stage2_vsync <= 1'b0;
        stage2_href <= 1'b0;
    end else begin
        if (ae_gain >= 8'd80) begin
            // 超高增益 (>5x)：噪声极大，需要强力滤波
            if (luma < 48) begin
                alpha <= 8'd160;  // 极暗+超高增益：强滤波 
            end else if (luma < 96) begin
                alpha <= 8'd128;  // 暗+超高增益：中强滤波 
            end else if (luma < 144) begin
                alpha <= 8'd96;   // 中等+超高增益：中等滤波 
            end else if (luma < 192) begin
                alpha <= 8'd80;   // 中亮+超高增益：弱滤波 
            end else if (luma < 240) begin
                alpha <= 8'd64;   // 亮+超高增益：轻微滤波 
            end else begin
                alpha <= 8'd48;   // 极亮+超高增益：极轻滤波 
            end
        end else if (ae_gain >= 8'd48) begin
            // 高增益 (3x-5x)：噪声较大，需要较强滤波
            if (luma < 48) begin
                alpha <= 8'd128;  // 极暗+高增益：中强滤波 
            end else if (luma < 96) begin
                alpha <= 8'd96;   // 暗+高增益：中等滤波 
            end else if (luma < 144) begin
                alpha <= 8'd80;   // 中等+高增益：弱滤波 
            end else if (luma < 192) begin
                alpha <= 8'd64;   // 中亮+高增益：轻微滤波
            end else if (luma < 240) begin
                alpha <= 8'd48;   // 亮+高增益：极轻滤波 
            end else begin
                alpha <= 8'd32;   // 极亮+高增益：微滤波 
            end
        end else if (ae_gain >= 8'd28) begin
            // 中增益 (1.75x-3x)：噪声中等，需要中等滤波
            if (luma < 48) begin
                alpha <= 8'd96;   // 极暗+中增益：中等滤波 
            end else if (luma < 96) begin
                alpha <= 8'd80;   // 暗+中增益：弱滤波 
            end else if (luma < 144) begin
                alpha <= 8'd64;   // 中等+中增益：轻微滤波 
            end else if (luma < 192) begin
                alpha <= 8'd48;   // 中亮+中增益：极轻滤波 
            end else if (luma < 240) begin
                alpha <= 8'd32;   // 亮+中增益：微滤波 
            end else begin
                alpha <= 8'd24;   // 极亮+中增益：极微滤波 
            end
        end else begin
            // 低增益 (<1.75x)：噪声较小，使用轻微滤波
            if (luma < 48) begin
                alpha <= 8'd80;   // 极暗+低增益：弱滤波 
            end else if (luma < 96) begin
                alpha <= 8'd64;   // 暗+低增益：轻微滤波 
            end else if (luma < 144) begin
                alpha <= 8'd48;   // 中等+低增益：极轻滤波
            end else if (luma < 192) begin
                alpha <= 8'd32;   // 中亮+低增益：微滤波 
            end else if (luma < 240) begin
                alpha <= 8'd24;   // 亮+低增益：极微滤波
            end else begin
                alpha <= 8'd16;   // 极亮+低增益：几乎不滤波
            end
        end
        
        stage2_r <= stage1_r;
        stage2_g <= stage1_g;
        stage2_b <= stage1_b;
        stage2_vsync <= stage1_vsync;
        stage2_href <= stage1_href;
    end
end

// Stage 3: IIR滤波计算

reg [7:0] prev_r, prev_g, prev_b; 
reg [15:0] weighted_r, weighted_g, weighted_b;
reg [7:0] stage3_r, stage3_g, stage3_b;
reg stage3_vsync, stage3_href;

reg in_vsync_d1;
wire vsync_rising = in_vsync && !in_vsync_d1;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        in_vsync_d1 <= 1'b0;
    end else begin
        in_vsync_d1 <= in_vsync;
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        prev_r <= 8'd0;
        prev_g <= 8'd0;
        prev_b <= 8'd0;
        weighted_r <= 16'd0;
        weighted_g <= 16'd0;
        weighted_b <= 16'd0;
        stage3_r <= 8'd0;
        stage3_g <= 8'd0;
        stage3_b <= 8'd0;
        stage3_vsync <= 1'b0;
        stage3_href <= 1'b0;
    
    end else begin
        if (vsync_rising) begin
            prev_r <= 8'd0;
            prev_g <= 8'd0;
            prev_b <= 8'd0;
        end
        if (stage2_href) begin
            weighted_r <= (alpha * prev_r) + ((8'd255 - alpha + 1'b1) * stage2_r);
            weighted_g <= (alpha * prev_g) + ((8'd255 - alpha + 1'b1) * stage2_g);
            weighted_b <= (alpha * prev_b) + ((8'd255 - alpha + 1'b1) * stage2_b);
            stage3_r <= weighted_r[15:8];
            stage3_g <= weighted_g[15:8];
            stage3_b <= weighted_b[15:8];
            prev_r <= weighted_r[15:8];
            prev_g <= weighted_g[15:8];
            prev_b <= weighted_b[15:8];
        end else begin
            stage3_r <= 8'd0;
            stage3_g <= 8'd0;
            stage3_b <= 8'd0;
        end
        
        stage3_vsync <= stage2_vsync;
        stage3_href <= stage2_href;
    end
end
// Stage 4: 输出选择
reg [7:0] bypass_r_d1, bypass_g_d1, bypass_b_d1;
reg [7:0] bypass_r_d2, bypass_g_d2, bypass_b_d2;
reg [7:0] bypass_r_d3, bypass_g_d3, bypass_b_d3;
reg bypass_vsync_d1, bypass_href_d1;
reg bypass_vsync_d2, bypass_href_d2;
reg bypass_vsync_d3, bypass_href_d3;
reg enable_d1, enable_d2, enable_d3;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        bypass_r_d1 <= 8'd0; bypass_g_d1 <= 8'd0; bypass_b_d1 <= 8'd0;
        bypass_r_d2 <= 8'd0; bypass_g_d2 <= 8'd0; bypass_b_d2 <= 8'd0;
        bypass_r_d3 <= 8'd0; bypass_g_d3 <= 8'd0; bypass_b_d3 <= 8'd0;
        bypass_vsync_d1 <= 1'b0; bypass_href_d1 <= 1'b0;
        bypass_vsync_d2 <= 1'b0; bypass_href_d2 <= 1'b0;
        bypass_vsync_d3 <= 1'b0; bypass_href_d3 <= 1'b0;
        enable_d1 <= 1'b0; enable_d2 <= 1'b0; enable_d3 <= 1'b0;
    end else begin
        bypass_r_d1 <= in_r; bypass_g_d1 <= in_g; bypass_b_d1 <= in_b;
        bypass_r_d2 <= bypass_r_d1; bypass_g_d2 <= bypass_g_d1; bypass_b_d2 <= bypass_b_d1;
        bypass_r_d3 <= bypass_r_d2; bypass_g_d3 <= bypass_g_d2; bypass_b_d3 <= bypass_b_d2;
        
        bypass_vsync_d1 <= in_vsync; bypass_href_d1 <= in_href;
        bypass_vsync_d2 <= bypass_vsync_d1; bypass_href_d2 <= bypass_href_d1;
        bypass_vsync_d3 <= bypass_vsync_d2; bypass_href_d3 <= bypass_href_d2;
        
        enable_d1 <= denoise_enable;
        enable_d2 <= enable_d1;
        enable_d3 <= enable_d2;
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_vsync <= 1'b0;
        out_href <= 1'b0;
        out_r <= 8'd0;
        out_g <= 8'd0;
        out_b <= 8'd0;
    end else begin
        out_vsync <= stage3_vsync;
        out_href <= stage3_href;    
        if (enable_d3) begin
            out_r <= stage3_r;
            out_g <= stage3_g;
            out_b <= stage3_b;
        end else begin
            out_r <= bypass_r_d3;
            out_g <= bypass_g_d3;
            out_b <= bypass_b_d3;
        end
    end
end

endmodule
