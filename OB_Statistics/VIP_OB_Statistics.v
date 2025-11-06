/*-----------------------------------------------------------------------
Module: VIP_OB_Statistics
光学黑区(Optical Black)统计模块
-----------------------------------------------------------------------*/

`timescale 1ns/1ps

module VIP_OB_Statistics
#(
    parameter   IMG_HDISP = 1280,   
    parameter   OB_LINES  = 4      
)
(
    input               clk,
    input               rst_n,
    
    // 输入图像流
    input               in_vsync,   
    input               in_href,    
    input       [7:0]   in_data,   
    
    // OB区域统计输出
    output reg  [7:0]   ob_black_level,    
    output reg          ob_valid           
);

// 信号延迟检测
reg         vsync_dly;
reg         href_dly;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        vsync_dly <= 1'b0;
        href_dly  <= 1'b0;
    end
    else begin
        vsync_dly <= in_vsync;
        href_dly  <= in_href;
    end
end

wire vsync_rising  = in_vsync && !vsync_dly;    // 帧开始
wire vsync_falling = !in_vsync && vsync_dly;    // 帧结束
wire href_falling  = !in_href && href_dly;      // 行结束

// 行计数器
reg [11:0] line_counter;    // 行计数器

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        line_counter <= 12'd0;
    end
    else begin
        if (vsync_rising) begin
            line_counter <= 12'd0;
        end
        else if (in_vsync && href_falling) begin
            line_counter <= line_counter + 1'b1;
        end
    end
end
reg [31:0] ob_accumulator;  // OB区域像素累加值
reg [15:0] ob_pixel_count;  // OB区域像素计数
wire is_ob_region = (line_counter < OB_LINES);

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        ob_accumulator  <= 32'd0;
        ob_pixel_count  <= 16'd0;
    end
    else begin
        if (vsync_rising) begin
            ob_accumulator  <= 32'd0;
            ob_pixel_count  <= 16'd0;
        end
        else if (in_vsync && in_href && is_ob_region) begin
            ob_accumulator  <= ob_accumulator + {24'd0, in_data};
            ob_pixel_count  <= ob_pixel_count + 1'b1;
        end
    end
end
localparam IDLE         = 2'd0;
localparam OB_COLLECTING = 2'd1;
localparam OB_CALC      = 2'd2;
localparam OB_DONE      = 2'd3;
reg [1:0] calc_state;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        calc_state      <= IDLE;
        ob_black_level  <= 8'd50;   
        ob_valid        <= 1'b0;
    end
    else begin
        case (calc_state)
            IDLE: begin
                ob_valid <= 1'b0;
                if (vsync_rising) begin
                    calc_state <= OB_COLLECTING;
                end
            end         
            OB_COLLECTING: begin
                if (line_counter >= OB_LINES) begin
                    calc_state <= OB_CALC;
                end
            end
            
            OB_CALC: begin
                
                if (ob_pixel_count > 16'd0) begin
                    ob_black_level <= ob_accumulator[19:12];  
                end
                else begin
                    ob_black_level <= 8'd50;  
                end
                
                ob_valid   <= 1'b1;
                calc_state <= OB_DONE;
            end
            
            OB_DONE: begin
                
                if (vsync_falling) begin
                    calc_state <= IDLE;
                end
            end
            
            default: begin
                calc_state <= IDLE;
            end
        endcase
    end
end

// 调试信号
reg [31:0] debug_accumulator;
reg [15:0] debug_pixel_count;
reg [7:0]  debug_black_level;
reg        debug_valid;

always @(posedge clk) begin
    debug_accumulator  <= ob_accumulator;
    debug_pixel_count  <= ob_pixel_count;
    debug_black_level  <= ob_black_level;
    debug_valid        <= ob_valid;
end
endmodule

