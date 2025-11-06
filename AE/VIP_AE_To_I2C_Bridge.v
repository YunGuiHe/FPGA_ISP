/*-----------------------------------------------------------------------
Module: VIP_AE_To_I2C_Bridge
AE输出到I2C命令转换桥接模块   
-----------------------------------------------------------------------*/

`timescale 1ns/1ps

module VIP_AE_To_I2C_Bridge
(
    input               clk,                    // System clock (96MHz)
    input               rst_n,                  // Reset
    
    // AE控制输入
    input               ae_update,              
    input       [15:0]  ae_exposure_time,       
    input       [7:0]   ae_analog_gain,         
    input       [7:0]   black_level_offset,     
    
    // 使能控制
    input               i2c_init_done,          
    
    // I2C控制器动态配置接口
    output reg  [23:0]  config_data,          
    output reg          config_data_valid      
);

//----------------------------------------------------
// 状态机定义（AD2020需要5个寄存器写入）
//----------------------------------------------------
localparam  IDLE            = 4'd0;
localparam  WAIT_INIT       = 4'd1;
localparam  WRITE_SHUTTER_L = 4'd2;  // 0x3048: SHUTTER0 [7:0]
localparam  WRITE_SHUTTER_M = 4'd3;  // 0x3049: SHUTTER0 [15:8]
localparam  WRITE_SHUTTER_H = 4'd4;  // 0x304A: SHUTTER0 [19:16]
localparam  WRITE_GAIN_0    = 4'd5;  // 0x3110: GAIN_0 [7:0]
localparam  WRITE_BLK_LEVEL = 4'd6;  // 0x3204: BLK_LEVEL [7:0]
localparam  COMPLETE        = 4'd7;

reg [3:0]   state;         // 状态寄存器
reg [7:0]   delay_counter;

//----------------------------------------------------
// AD2020寄存器地址定义
//----------------------------------------------------
// 曝光时间寄存器
localparam  ADDR_SHUTTER_L   = 16'h3048;  // SHUTTER0 [7:0]
localparam  ADDR_SHUTTER_M   = 16'h3049;  // SHUTTER0 [15:8]
localparam  ADDR_SHUTTER_H   = 16'h304A;  // SHUTTER0 [19:16]

// 增益寄存器
localparam  ADDR_GAIN_0      = 16'h3110;  // GAIN_0 [7:0]

// 黑电平寄存器
localparam  ADDR_BLK_LEVEL   = 16'h3204;  // BLK_LEVEL [7:0]

//----------------------------------------------------
// 曝光和增益值转换
//----------------------------------------------------
// 曝光时间
wire [19:0] exposure_value = {4'b0000, ae_exposure_time};
wire [7:0] gain_db_value = (ae_analog_gain > 8'd16) ? 
                           ((ae_analog_gain - 8'd16) >> 1) : 8'd0;
//----------------------------------------------------
// 存储曝光和增益值
//----------------------------------------------------
reg [19:0]  stored_exposure;  
reg [7:0]   stored_gain;      
reg [7:0]   stored_blk_level; 

//----------------------------------------------------
// 跨时钟域同步 
//----------------------------------------------------
reg         ae_update_sync1, ae_update_sync2, ae_update_sync3;
wire        ae_update_pulse;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        ae_update_sync1 <= 1'b0;
        ae_update_sync2 <= 1'b0;
        ae_update_sync3 <= 1'b0;
    end else begin
        ae_update_sync1 <= ae_update;        
        ae_update_sync2 <= ae_update_sync1; 
        ae_update_sync3 <= ae_update_sync2;  
    end
end

assign ae_update_pulse = ae_update_sync2 && !ae_update_sync3;

//----------------------------------------------------
// 启动延迟计数器
//----------------------------------------------------
reg [7:0]   frame_count;
reg         ae_enabled;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        frame_count <= 8'd0;
        ae_enabled <= 1'b0;
    end else begin
        if (!ae_enabled && i2c_init_done) begin
            if (ae_update_pulse) begin
                if (frame_count < 8'd20) begin  
                    frame_count <= frame_count + 1'b1;
                end else begin
                    ae_enabled <= 1'b1;
                end
            end
        end
    end
end

//----------------------------------------------------
// 状态机主逻辑
//----------------------------------------------------
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
        config_data <= 24'd0;
        config_data_valid <= 1'b0;
        stored_exposure <= 20'd0;
        stored_gain <= 8'd0;
        stored_blk_level <= 8'd50;  
        delay_counter <= 8'd0;
    end else begin
        case (state)
            IDLE: begin
                config_data_valid <= 1'b0;
                delay_counter <= 8'd0;     
                if (ae_update_pulse && ae_enabled && i2c_init_done) begin
                    stored_exposure <= exposure_value;
                    stored_gain <= gain_db_value;
                    stored_blk_level <= black_level_offset;  
                    state <= WRITE_SHUTTER_L;
                end
            end
            
            WRITE_SHUTTER_L: begin
                config_data <= {ADDR_SHUTTER_L, stored_exposure[7:0]};
                config_data_valid <= 1'b1;
                delay_counter <= 8'd0;
                state <= WRITE_SHUTTER_M;
            end
            
            WRITE_SHUTTER_M: begin  
                if (delay_counter < 8'd10) begin
                    config_data_valid <= 1'b0;
                    delay_counter <= delay_counter + 1'b1;
                end else begin
                    config_data <= {ADDR_SHUTTER_M, stored_exposure[15:8]};
                    config_data_valid <= 1'b1;
                    delay_counter <= 8'd0;
                    state <= WRITE_SHUTTER_H;
                end
            end
            
            WRITE_SHUTTER_H: begin
                if (delay_counter < 8'd10) begin
                    config_data_valid <= 1'b0;
                    delay_counter <= delay_counter + 1'b1;
                end else begin
                    config_data <= {ADDR_SHUTTER_H, 4'b0000, stored_exposure[19:16]};
                    config_data_valid <= 1'b1;
                    delay_counter <= 8'd0;
                    state <= WRITE_GAIN_0;
                end
            end
            
            WRITE_GAIN_0: begin
                if (delay_counter < 8'd10) begin
                    config_data_valid <= 1'b0;
                    delay_counter <= delay_counter + 1'b1;
                end else begin
                    config_data <= {ADDR_GAIN_0, stored_gain[7:0]};
                    config_data_valid <= 1'b1;
                    delay_counter <= 8'd0;
                    state <= WRITE_BLK_LEVEL;  
                end
            end
            
            WRITE_BLK_LEVEL: begin
                if (delay_counter < 8'd10) begin
                    config_data_valid <= 1'b0;
                    delay_counter <= delay_counter + 1'b1;
                end else begin
                    config_data <= {ADDR_BLK_LEVEL, stored_blk_level[7:0]};
                    config_data_valid <= 1'b1;
                    delay_counter <= 8'd0;
                    state <= COMPLETE;
                end
            end
            
            COMPLETE: begin
                if (delay_counter < 8'd10) begin
                    config_data_valid <= 1'b0;
                    delay_counter <= delay_counter + 1'b1;
                end else begin
                    config_data_valid <= 1'b0;
                    state <= IDLE;
                end
            end
            
            default: begin
                state <= IDLE;
                config_data_valid <= 1'b0;
            end
        endcase
    end
end

endmodule

