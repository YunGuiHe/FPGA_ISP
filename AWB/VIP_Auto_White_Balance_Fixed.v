/*-----------------------------------------------------------------------
Module: VIP_Auto_White_Balance_Fixed
自动白平衡模块
-----------------------------------------------------------------------*/

`timescale 1ns/1ps

module VIP_Auto_White_Balance_Fixed
#(
    parameter   [13:0]  IMG_HDISP = 1280,   // Image width
    parameter   [13:0]  IMG_VDISP = 720,    // Image height
    parameter   [7:0]   ALPHA = 8'd64       // Smoothing factor (simplified)
)
(
    // Global clock and reset
    input               clk,                // Pixel clock
    input               rst_n,              // Active low reset
    
    // Control signals
    input               awb_enable,         // Enable AWB (1=enable, 0=bypass)
    
    // Input RGB data
    input               in_vsync,           // Frame valid signal
    input               in_href,            // Line valid signal  
    input       [7:0]   in_r,               // Red channel input
    input       [7:0]   in_g,               // Green channel input
    input       [7:0]   in_b,               // Blue channel input
    
    // Output RGB data with AWB applied
    output reg          out_vsync,          // Frame valid signal (delayed)
    output reg          out_href,           // Line valid signal (delayed)
    output reg  [7:0]   out_r,              // Red channel output
    output reg  [7:0]   out_g,              // Green channel output
    output reg  [7:0]   out_b,              // Blue channel output
    
    // Debug outputs
    output      [15:0]  gain_r_debug,       // Current R gain for debug
    output      [15:0]  gain_b_debug        // Current B gain for debug
);

// Internal signals and registers

// Frame statistics 
reg [31:0]  acc_r;              // R channel accumulator
reg [31:0]  acc_g;              // G channel accumulator  
reg [31:0]  acc_b;              // B channel accumulator

// Frame statistics 
reg [15:0]  avg_r;              // Average R value (shifted)
reg [15:0]  avg_g;              // Average G value (shifted)
reg [15:0]  avg_b;              // Average B value (shifted)

// AWB gains
reg [15:0]  gain_r;             // R channel gain
reg [15:0]  gain_b;             // B channel gain

// Frame synchronization
reg [1:0]   vsync_d;            // vsync delay register for edge detection
wire        vsync_rising;       // Rising edge of vsync
wire        vsync_falling;      // Falling edge of vsync

// Pipeline delay for data alignment
reg [7:0]   in_r_d1, in_r_d2;
reg [7:0]   in_g_d1, in_g_d2;
reg [7:0]   in_b_d1, in_b_d2;
reg         in_href_d1, in_href_d2;
reg         in_vsync_d1, in_vsync_d2;

// Vsync edge detection
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        vsync_d <= 2'b00;
    else
        vsync_d <= {vsync_d[0], in_vsync};
end

assign vsync_rising  = (vsync_d == 2'b01);  // Frame start
assign vsync_falling = (vsync_d == 2'b10);  // Frame end

// Stage 1: Statistics Collection
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        acc_r <= 32'd0;
        acc_g <= 32'd0;
        acc_b <= 32'd0;
    end
    else if (vsync_rising) begin
        // Reset accumulators at frame start
        acc_r <= 32'd0;
        acc_g <= 32'd0;
        acc_b <= 32'd0;
    end
    else if (in_vsync && in_href && awb_enable) begin
        // Accumulate during active pixels
        acc_r <= acc_r + in_r;
        acc_g <= acc_g + in_g;
        acc_b <= acc_b + in_b;
    end
end

// Stage 2: Calculate Average Values using Fixed-Point Division
wire [63:0] mul_r_temp, mul_g_temp, mul_b_temp;  

// 计算乘法结果
assign mul_r_temp = acc_r * 64'd19088743;  
assign mul_g_temp = acc_g * 64'd19088743;
assign mul_b_temp = acc_b * 64'd19088743;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        avg_r <= 16'd128;
        avg_g <= 16'd128;
        avg_b <= 16'd128;
    end
    else if (vsync_falling && awb_enable) begin
        avg_r <= mul_r_temp[59:44];  
        avg_g <= mul_g_temp[59:44];  
        avg_b <= mul_b_temp[59:44];  
    end
end

// Stage 3: Calculate Gray World Gains
reg [15:0]  avg_total;        // 总平均值 K
reg [15:0]  calc_gain_r;      // 计算的R增益
reg [15:0]  calc_gain_g;      // 计算的G增益  
reg [15:0]  calc_gain_b;      // 计算的B增益

// 计算总平均值
wire [17:0] sum_rgb = avg_r + avg_g + avg_b;  // 18位累加器
wire [15:0] avg_total_calc;
wire [33:0] mul_temp = sum_rgb * 16'd21845;
assign avg_total_calc = mul_temp[31:16];  

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        avg_total <= 16'd128;
    end
    else if (vsync_falling && awb_enable) begin
        avg_total <= avg_total_calc;
    end
end

wire [15:0] reciprocal_r, reciprocal_g, reciprocal_b;

Reciprocal_LUT u_lut_r (
    .value(avg_r[7:0]),
    .reciprocal(reciprocal_r)
);

Reciprocal_LUT u_lut_g (
    .value(avg_g[7:0]),
    .reciprocal(reciprocal_g)
);

Reciprocal_LUT u_lut_b (
    .value(avg_b[7:0]),
    .reciprocal(reciprocal_b)
);

wire [31:0] gain_r_temp, gain_g_temp, gain_b_temp;

assign gain_r_temp = avg_total * reciprocal_r;
assign gain_g_temp = avg_total * reciprocal_g;
assign gain_b_temp = avg_total * reciprocal_b;

always @(*) begin
    
    if (avg_r == 0) begin
        calc_gain_r = 16'd256;  
    end else begin
        calc_gain_r = gain_r_temp[23:8];  
        if (calc_gain_r > 16'd512)
            calc_gain_r = 16'd512;
        else if (calc_gain_r < 16'd128)
            calc_gain_r = 16'd128;
    end
    
    // G通道增益
    if (avg_g == 0) begin
        calc_gain_g = 16'd256;
    end else begin
        calc_gain_g = gain_g_temp[23:8]; 
        if (calc_gain_g > 16'd512)
            calc_gain_g = 16'd512;
        else if (calc_gain_g < 16'd128)
            calc_gain_g = 16'd128;
    end
    
    // B通道增益
    if (avg_b == 0) begin
        calc_gain_b = 16'd256;
    end else begin
        calc_gain_b = gain_b_temp[23:8];  
        if (calc_gain_b > 16'd512)
            calc_gain_b = 16'd512;
        else if (calc_gain_b < 16'd128)
            calc_gain_b = 16'd128;
    end
end

// Stage 4: Smooth Gain Transition

reg [15:0] gain_g;  

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        gain_r <= 16'd256;  // Default 1.0x
        gain_g <= 16'd256;  // Default 1.0x
        gain_b <= 16'd256;  // Default 1.0x
    end
    else if (vsync_falling && awb_enable) begin
        gain_r <= ((gain_r + calc_gain_r + calc_gain_r + calc_gain_r) >> 2);
        gain_g <= ((gain_g + calc_gain_g + calc_gain_g + calc_gain_g) >> 2);
        gain_b <= ((gain_b + calc_gain_b + calc_gain_b + calc_gain_b) >> 2);
    end
    else if (!awb_enable) begin
        gain_r <= 16'd256;
        gain_g <= 16'd256;
        gain_b <= 16'd256;
    end
end

// Stage 5: Apply Gains to Input Data

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        in_r_d1 <= 8'd0;
        in_g_d1 <= 8'd0;
        in_b_d1 <= 8'd0;
        in_href_d1 <= 1'b0;
        in_vsync_d1 <= 1'b0;
    end
    else begin
        in_r_d1 <= in_r;
        in_g_d1 <= in_g;
        in_b_d1 <= in_b;
        in_href_d1 <= in_href;
        in_vsync_d1 <= in_vsync;
    end
end

reg [23:0]  r_mult;
reg [23:0]  g_mult;  
reg [23:0]  b_mult;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        r_mult <= 24'd0;
        g_mult <= 24'd0;
        b_mult <= 24'd0;
        in_href_d2 <= 1'b0;
        in_vsync_d2 <= 1'b0;
    end
    else begin
        if (awb_enable) begin
            r_mult <= in_r_d1 * gain_r; 
            g_mult <= in_g_d1 * gain_g;  
            b_mult <= in_b_d1 * gain_b;
        end
        else begin    
            r_mult <= {in_r_d1, 8'd0};  
            g_mult <= {in_g_d1, 8'd0};  
            b_mult <= {in_b_d1, 8'd0};  
        end
        in_href_d2 <= in_href_d1;
        in_vsync_d2 <= in_vsync_d1;
    end
end

wire [31:0] r_temp = r_mult[23:8] * 16'd370;  
wire [31:0] b_temp = b_mult[23:8] * 16'd350;  
wire [31:0] g_temp = g_mult[23:8] * 16'd340;  

wire [15:0] r_scaled = r_temp[23:8];  
wire [15:0] g_scaled = g_temp[23:8];  
wire [15:0] b_scaled = b_temp[23:8];  

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_r <= 8'd0;
        out_g <= 8'd0;
        out_b <= 8'd0;
        out_href <= 1'b0;
        out_vsync <= 1'b0;
    end
    else begin
        // Saturate to 8-bit range for all channels
        out_r <= (r_scaled > 16'd255) ? 8'd255 : r_scaled[7:0];
        out_g <= (g_scaled > 16'd255) ? 8'd255 : g_scaled[7:0];  
        out_b <= (b_scaled > 16'd255) ? 8'd255 : b_scaled[7:0];
        out_href <= in_href_d2;
        out_vsync <= in_vsync_d2;
    end
end

// Debug outputs
assign gain_r_debug = gain_r;
assign gain_b_debug = gain_b;

endmodule

