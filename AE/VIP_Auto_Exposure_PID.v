/*-----------------------------------------------------------------------
Module: VIP_Auto_Exposure_PID
基于模糊PD算法的自动曝光模块 
-----------------------------------------------------------------------*/

`timescale 1ns/1ps

module VIP_Auto_Exposure_PID
#(
    parameter   [13:0]  IMG_HDISP = 1280,       
    parameter   [13:0]  IMG_VDISP = 720,        
    parameter   [7:0]   TARGET_Y = 8'd100       
)
(
    // Global clock and reset
    input               clk,                    
    input               rst_n,                  
    
    // Control signals
    input               ae_enable,             
    
    // Input RGB data
    input               in_vsync,               
    input               in_href,                
    input       [7:0]   in_r,                   
    input       [7:0]   in_g,                   
    input       [7:0]   in_b,                   
    
    // Output RGB data (passthrough with 1 clock delay)
    output reg          out_vsync,              
    output reg          out_href,               
    output reg  [7:0]   out_r,                  
    output reg  [7:0]   out_g,                  
    output reg  [7:0]   out_b,                  
    
    // Exposure control outputs
    output reg          ae_update,              
    output reg  [15:0]  ae_exposure_time,       
    output reg  [7:0]   ae_analog_gain,        

    // Black level offset output
    output reg  [7:0]   black_level_offset,    
    
    // OB Statistics input (from VIP_OB_Statistics module)
    input       [7:0]   ob_black_level,         
    input               ob_valid,               
    
    // Debug outputs
    output      [7:0]   current_brightness,     
    output      [15:0]  highlight_pixels,       
    
    // PD Debug outputs (for HDMI OSD display)
    output reg signed [8:0]   debug_error,           
    output reg signed [8:0]   debug_error_derivative,
    output reg signed [15:0]  debug_kp_adaptive,     
    output reg signed [15:0]  debug_kd_adaptive,     
    output reg signed [31:0]  debug_pd_output,       
    output reg        [15:0]  debug_exposure_level, 
    output reg signed [15:0]  debug_adjustment,     
    output reg        [15:0]  debug_target_level,    
    output reg        [15:0]  debug_current_level,   
    output reg signed [31:0]  debug_new_level        
);

//----------------------------------------------------
// Parameters - PID控制参数
//----------------------------------------------------
// 曝光控制范围
localparam EXPOSURE_MIN = 16'd50;               // 最小曝光时间
localparam EXPOSURE_MAX = 16'd800;              // 最大曝光时间
localparam EXPOSURE_INIT = 16'd300;             // 初始曝光时间

localparam GAIN_MIN     = 8'd16;                // 最小增益
localparam GAIN_MAX     = 8'd96;               // 最大增益
localparam GAIN_INIT    = 8'd24;                // 初始增益

// 自适应PD控制器参数
localparam signed [15:0] KP_MAX = 16'sd768;     
localparam signed [15:0] KP_MIN = 16'sd128;      
localparam signed [15:0] KD_MAX = 16'sd512;      
localparam signed [15:0] KD_MIN = 16'sd64;       

// KI = 0 (无积分项，避免积分饱和和超调)

// 自适应增益切换阈值
localparam signed [8:0] ERROR_LARGE = 9'sd40;    
localparam signed [8:0] ERROR_SMALL = 9'sd10;  

// 死区阈值（误差在此范围内不调整，减少抖动）
localparam signed [8:0] DEADZONE = 9'sd2;        

// 过曝保护阈值（避免极强光下的振荡）
localparam [7:0] OVEREXPOSURE_THRESHOLD = 8'd220;  

// 曝光等级范围（单一控制变量）
// 映射关系：0~750 → 时间调整(50~800行, 增益16)
//          750~1500 → 时间800行, 增益调整(16~128)
localparam signed [31:0] EXPOSURE_LEVEL_MIN = 32'sd50;   // 最小曝光等级
localparam signed [31:0] EXPOSURE_LEVEL_MAX = 32'sd1500; // 最大曝光等级
localparam [15:0] EXPOSURE_LEVEL_INIT = 16'd300;         // 初始曝光等级
localparam [15:0] EXPOSURE_LEVEL_THRESHOLD = 16'd800; 

//----------------------------------------------------
// 模糊控制器参数定义
//----------------------------------------------------
// 模糊集合定义（7个模糊子集）：
// NB、NM、NS、ZO、PS、PM、PB

// 误差模糊划分边界
localparam signed [8:0] E_NB_THRESHOLD = 9'sd60;   
localparam signed [8:0] E_NM_THRESHOLD = 9'sd40;   
localparam signed [8:0] E_NS_THRESHOLD = 9'sd20;  
localparam signed [8:0] E_ZO_THRESHOLD = 9'sd5;    

// 误差微分模糊划分边界
localparam signed [8:0] EC_NB_THRESHOLD = 9'sd30;  
localparam signed [8:0] EC_NM_THRESHOLD = 9'sd20;  
localparam signed [8:0] EC_NS_THRESHOLD = 9'sd10;  
localparam signed [8:0] EC_ZO_THRESHOLD = 9'sd3;  

// KP模糊输出量化范围
localparam signed [15:0] KP_FUZZY_MIN = 16'sd128;  
localparam signed [15:0] KP_FUZZY_MAX = 16'sd2048;

// KD模糊输出量化范围
localparam signed [15:0] KD_FUZZY_MIN = 16'sd64;   
localparam signed [15:0] KD_FUZZY_MAX = 16'sd1536; 

//----------------------------------------------------
// Stage 1: 帧同步信号检测
//----------------------------------------------------
reg         vsync_dly;
wire        vsync_rising  = in_vsync && !vsync_dly;
wire        vsync_falling = !in_vsync && vsync_dly;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        vsync_dly <= 1'b0;
    else
        vsync_dly <= in_vsync;
end

//----------------------------------------------------
// Stage 2: 亮度计算与统计
//----------------------------------------------------
wire [9:0] luma_sum = {2'b0, in_r} + {1'b0, in_g, 1'b0} + {2'b0, in_b};
wire [7:0] luma = luma_sum[9:2];

// 亮度累加器
reg [31:0] acc_luma;            
reg [19:0] total_pixels;       

// 像素统计
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        acc_luma <= 32'd0;
        total_pixels <= 20'd0;
    end
    else begin
        if (vsync_rising) begin
            acc_luma <= 32'd0;
            total_pixels <= 20'd0;
        end
        else if (in_href && in_vsync) begin 
            acc_luma <= acc_luma + luma;
            total_pixels <= total_pixels + 1'b1;
        end
    end
end

// 计算平均亮度
reg [7:0] avg_brightness_reg;

// 组合逻辑：精确除法计算
reg [19:0] temp_step1;      
reg [35:0] temp_step2;      
reg [7:0]  temp_result;     

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        avg_brightness_reg <= 8'd0;
    end else begin
        if (vsync_falling && (total_pixels > 20'd0)) begin
            temp_step1 = acc_luma[31:12];
            temp_step2 = temp_step1 * 20'd291;
            temp_result = temp_step2[23:16];
            avg_brightness_reg <= temp_result;
        end
    end
end

// Debug outputs
assign current_brightness = avg_brightness_reg;
assign highlight_pixels = 16'd0;  

//----------------------------------------------------
// 模糊推理函数定义
//----------------------------------------------------
function [2:0] fuzzify_error;
    input signed [8:0] e;
    input signed [8:0] e_abs;
    begin
        if (e_abs > E_NB_THRESHOLD)
            fuzzify_error = (e > 0) ? 3'd6 : 3'd0;  // PB : NB
        else if (e_abs > E_NM_THRESHOLD)
            fuzzify_error = (e > 0) ? 3'd5 : 3'd1;  // PM : NM
        else if (e_abs > E_NS_THRESHOLD)
            fuzzify_error = (e > 0) ? 3'd4 : 3'd2;  // PS : NS
        else if (e_abs > E_ZO_THRESHOLD)
            fuzzify_error = 3'd3;                   // ZO
        else
            fuzzify_error = 3'd3;                   // ZO
    end
endfunction
// 误差微分模糊化函数
function [2:0] fuzzify_error_derivative;
    input signed [8:0] ec;
    input signed [8:0] ec_abs;
    begin
        if (ec_abs > EC_NB_THRESHOLD)
            fuzzify_error_derivative = (ec > 0) ? 3'd6 : 3'd0;  // PB : NB
        else if (ec_abs > EC_NM_THRESHOLD)
            fuzzify_error_derivative = (ec > 0) ? 3'd5 : 3'd1;  // PM : NM
        else if (ec_abs > EC_NS_THRESHOLD)
            fuzzify_error_derivative = (ec > 0) ? 3'd4 : 3'd2;  // PS : NS
        else if (ec_abs > EC_ZO_THRESHOLD)
            fuzzify_error_derivative = 3'd3;                    // ZO
        else
            fuzzify_error_derivative = 3'd3;                    // ZO
    end
endfunction
// 模糊规则表
function [2:0] fuzzy_rule_kp;
    input [2:0] e_fuzzy;
    input [2:0] ec_fuzzy;
    reg [2:0] kp_table [0:6][0:6];
    begin
        kp_table[0][0] = 3'd6; kp_table[0][1] = 3'd6; kp_table[0][2] = 3'd6; kp_table[0][3] = 3'd5; kp_table[0][4] = 3'd4; kp_table[0][5] = 3'd3; kp_table[0][6] = 3'd2;  // NB行：亮度过高(需减曝光)
        kp_table[1][0] = 3'd6; kp_table[1][1] = 3'd6; kp_table[1][2] = 3'd5; kp_table[1][3] = 3'd5; kp_table[1][4] = 3'd4; kp_table[1][5] = 3'd3; kp_table[1][6] = 3'd2;  // NM行
        kp_table[2][0] = 3'd6; kp_table[2][1] = 3'd5; kp_table[2][2] = 3'd5; kp_table[2][3] = 3'd4; kp_table[2][4] = 3'd3; kp_table[2][5] = 3'd2; kp_table[2][6] = 3'd1;  // NS行
        kp_table[3][0] = 3'd5; kp_table[3][1] = 3'd4; kp_table[3][2] = 3'd4; kp_table[3][3] = 3'd3; kp_table[3][4] = 3'd4; kp_table[3][5] = 3'd4; kp_table[3][6] = 3'd5;  // ZO行：接近目标，增强响应
        kp_table[4][0] = 3'd1; kp_table[4][1] = 3'd2; kp_table[4][2] = 3'd3; kp_table[4][3] = 3'd4; kp_table[4][4] = 3'd5; kp_table[4][5] = 3'd5; kp_table[4][6] = 3'd6;  // PS行
        kp_table[5][0] = 3'd2; kp_table[5][1] = 3'd3; kp_table[5][2] = 3'd4; kp_table[5][3] = 3'd5; kp_table[5][4] = 3'd5; kp_table[5][5] = 3'd6; kp_table[5][6] = 3'd6;  // PM行
        kp_table[6][0] = 3'd2; kp_table[6][1] = 3'd3; kp_table[6][2] = 3'd4; kp_table[6][3] = 3'd5; kp_table[6][4] = 3'd6; kp_table[6][5] = 3'd6; kp_table[6][6] = 3'd6;  // PB行：亮度过低(需增曝光)
        
        fuzzy_rule_kp = kp_table[e_fuzzy][ec_fuzzy];
    end
endfunction

// 模糊规则表
function [2:0] fuzzy_rule_kd;
    input [2:0] e_fuzzy;
    input [2:0] ec_fuzzy;
    reg [2:0] kd_table [0:6][0:6];
    begin
        kd_table[0][0] = 3'd2; kd_table[0][1] = 3'd3; kd_table[0][2] = 3'd4; kd_table[0][3] = 3'd5; kd_table[0][4] = 3'd6; kd_table[0][5] = 3'd6; kd_table[0][6] = 3'd6;  // NB行：误差负大
        kd_table[1][0] = 3'd2; kd_table[1][1] = 3'd3; kd_table[1][2] = 3'd4; kd_table[1][3] = 3'd5; kd_table[1][4] = 3'd5; kd_table[1][5] = 3'd6; kd_table[1][6] = 3'd6;  // NM行
        kd_table[2][0] = 3'd1; kd_table[2][1] = 3'd2; kd_table[2][2] = 3'd3; kd_table[2][3] = 3'd4; kd_table[2][4] = 3'd4; kd_table[2][5] = 3'd5; kd_table[2][6] = 3'd5;  // NS行
        kd_table[3][0] = 3'd1; kd_table[3][1] = 3'd2; kd_table[3][2] = 3'd3; kd_table[3][3] = 3'd3; kd_table[3][4] = 3'd3; kd_table[3][5] = 3'd2; kd_table[3][6] = 3'd1;  // ZO行：对称+增强阻尼
        kd_table[4][0] = 3'd5; kd_table[4][1] = 3'd5; kd_table[4][2] = 3'd4; kd_table[4][3] = 3'd4; kd_table[4][4] = 3'd3; kd_table[4][5] = 3'd2; kd_table[4][6] = 3'd1;  // PS行
        kd_table[5][0] = 3'd6; kd_table[5][1] = 3'd6; kd_table[5][2] = 3'd5; kd_table[5][3] = 3'd5; kd_table[5][4] = 3'd4; kd_table[5][5] = 3'd3; kd_table[5][6] = 3'd2;  // PM行
        kd_table[6][0] = 3'd6; kd_table[6][1] = 3'd6; kd_table[6][2] = 3'd6; kd_table[6][3] = 3'd5; kd_table[6][4] = 3'd4; kd_table[6][5] = 3'd3; kd_table[6][6] = 3'd2;  // PB行：误差正大
        
        fuzzy_rule_kd = kd_table[e_fuzzy][ec_fuzzy];
    end
endfunction

// 量化函数
function signed [15:0] quantize_kp;
    input [2:0] level;  
    reg signed [15:0] kp_value;
    begin
        case (level)
            3'd0: kp_value = KP_FUZZY_MIN;                                                    // 0.25
            3'd1: kp_value = KP_FUZZY_MIN + ((KP_FUZZY_MAX - KP_FUZZY_MIN) * 1) / 6;          // 0.875
            3'd2: kp_value = KP_FUZZY_MIN + ((KP_FUZZY_MAX - KP_FUZZY_MIN) * 2) / 6;          // 1.5
            3'd3: kp_value = KP_FUZZY_MIN + ((KP_FUZZY_MAX - KP_FUZZY_MIN) * 3) / 6;          // 2.125
            3'd4: kp_value = KP_FUZZY_MIN + ((KP_FUZZY_MAX - KP_FUZZY_MIN) * 4) / 6;          // 2.75
            3'd5: kp_value = KP_FUZZY_MIN + ((KP_FUZZY_MAX - KP_FUZZY_MIN) * 5) / 6;          // 3.375
            3'd6: kp_value = KP_FUZZY_MAX;                                                    // 4.0
            default: kp_value = (KP_FUZZY_MIN + KP_FUZZY_MAX) / 2;                            // 2.125
        endcase
        quantize_kp = kp_value;
    end
endfunction

function signed [15:0] quantize_kd;
    input [2:0] level;  // 输入级别 0-6
    reg signed [15:0] kd_value;
    begin
        case (level)
            3'd0: kd_value = KD_FUZZY_MIN;                                                    // 0.125
            3'd1: kd_value = KD_FUZZY_MIN + ((KD_FUZZY_MAX - KD_FUZZY_MIN) * 1) / 6;          // 0.615
            3'd2: kd_value = KD_FUZZY_MIN + ((KD_FUZZY_MAX - KD_FUZZY_MIN) * 2) / 6;          // 1.104
            3'd3: kd_value = KD_FUZZY_MIN + ((KD_FUZZY_MAX - KD_FUZZY_MIN) * 3) / 6;          // 1.594
            3'd4: kd_value = KD_FUZZY_MIN + ((KD_FUZZY_MAX - KD_FUZZY_MIN) * 4) / 6;          // 2.083
            3'd5: kd_value = KD_FUZZY_MIN + ((KD_FUZZY_MAX - KD_FUZZY_MIN) * 5) / 6;          // 2.573
            3'd6: kd_value = KD_FUZZY_MAX;                                                    // 3.0
            default: kd_value = (KD_FUZZY_MIN + KD_FUZZY_MAX) / 2;                            // 1.594
        endcase
        quantize_kd = kd_value;
    end
endfunction

//----------------------------------------------------
// Stage 3: PID控制器状态机
//----------------------------------------------------
localparam AE_IDLE      = 2'd0;
localparam AE_CALCULATE = 2'd1;
localparam AE_UPDATE    = 2'd2;

reg [1:0]   ae_state;

// PD控制器变量
reg signed [8:0]   error;              
reg signed [8:0]   error_last;         
reg signed [8:0]   error_derivative;   
reg signed [8:0]   error_abs;          

// 模糊PD参数
reg signed [15:0]  kp_adaptive;        // 模糊KP增益
reg signed [15:0]  kd_adaptive;        // 模糊KD增益

// 模糊推理中间变量
reg signed [8:0]   error_derivative_abs;      
reg [2:0]          e_fuzzy_index;              
reg [2:0]          ec_fuzzy_index;             
reg [2:0]          kp_fuzzy_level;             
reg [2:0]          kd_fuzzy_level;            

// 模糊推理实时计算变量
reg signed [8:0]   error_abs_now;             
reg signed [8:0]   error_derivative_now;     
reg signed [8:0]   error_derivative_abs_now;  

// PD输出
reg signed [31:0]  pd_output;          

// 曝光等级
reg [15:0]  exposure_level;            
reg [15:0]  target_exposure_level;     

// PD计算临时变量
reg signed [15:0] adjustment;
reg signed [31:0] new_level_signed;

localparam AE_UPDATE_INTERVAL = 3'd1;   
reg [2:0]   frame_counter;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        ae_state <= AE_IDLE;
        ae_update <= 1'b0;
        ae_exposure_time <= EXPOSURE_INIT;
        ae_analog_gain <= GAIN_INIT;
        
        error <= 9'd0;
        error_last <= 9'd0;
        error_derivative <= 9'd0;
        error_abs <= 9'd0;
        kp_adaptive <= KP_MAX;
        kd_adaptive <= KD_MAX;
        pd_output <= 32'd0;
        
        error_derivative_abs <= 9'd0;
        e_fuzzy_index <= 3'd3;    
        ec_fuzzy_index <= 3'd3;   
        kp_fuzzy_level <= 3'd3;   
        kd_fuzzy_level <= 3'd3;   
        
        
        error_abs_now <= 9'd0;
        error_derivative_now <= 9'd0;
        error_derivative_abs_now <= 9'd0;
        
        exposure_level <= EXPOSURE_LEVEL_INIT;
        target_exposure_level <= EXPOSURE_LEVEL_INIT;
        
        frame_counter <= 3'd0;
        black_level_offset <= 8'd50;
        
        debug_error <= 9'd0;
        debug_error_derivative <= 9'd0;
        debug_kp_adaptive <= 16'd0;
        debug_kd_adaptive <= 16'd0;
        debug_pd_output <= 32'd0;
        debug_exposure_level <= 16'd0;
        debug_adjustment <= 16'd0;
        debug_target_level <= 16'd0;
        debug_current_level <= 16'd0;
        debug_new_level <= 32'd0;
    end
    else begin
        case (ae_state)
            AE_IDLE: begin
                ae_update <= 1'b0;
                if (vsync_falling && ae_enable) begin
                    if (frame_counter >= (AE_UPDATE_INTERVAL - 1)) begin
                        frame_counter <= 3'd0;
                        ae_state <= AE_CALCULATE;
                    end else begin
                        frame_counter <= frame_counter + 1'b1;
                        ae_state <= AE_IDLE;
                    end
                end
            end
            
            AE_CALCULATE: begin
                // 过曝保护
                if (avg_brightness_reg >= OVEREXPOSURE_THRESHOLD) begin
                    target_exposure_level <= EXPOSURE_LEVEL_MIN[15:0];
                    debug_target_level <= EXPOSURE_LEVEL_MIN[15:0];
                    ae_state <= AE_UPDATE;
                end
                else begin                   
                    error <= $signed({1'b0, TARGET_Y}) - $signed({1'b0, avg_brightness_reg});
                    error_derivative <= error - error_last;                   
                    error_abs <= (error[8]) ? -error : error;
                    error_abs_now = (error[8]) ? -error : error;
                    error_derivative_now = error - error_last;
                    error_derivative_abs_now = (error_derivative_now[8]) ? -error_derivative_now : error_derivative_now;
                    error_derivative_abs <= error_derivative_abs_now;
                    e_fuzzy_index <= fuzzify_error(error, error_abs_now);
                    ec_fuzzy_index <= fuzzify_error_derivative(error_derivative_now, error_derivative_abs_now);
                    kp_fuzzy_level <= fuzzy_rule_kp(
                        fuzzify_error(error, error_abs_now), 
                        fuzzify_error_derivative(error_derivative_now, error_derivative_abs_now)
                    );
                    kd_fuzzy_level <= fuzzy_rule_kd(
                        fuzzify_error(error, error_abs_now), 
                        fuzzify_error_derivative(error_derivative_now, error_derivative_abs_now)
                    );
                    kp_adaptive <= quantize_kp(
                        fuzzy_rule_kp(
                            fuzzify_error(error, error_abs_now), 
                            fuzzify_error_derivative(error_derivative_now, error_derivative_abs_now)
                        )
                    );
                    kd_adaptive <= quantize_kd(
                        fuzzy_rule_kd(
                            fuzzify_error(error, error_abs_now), 
                            fuzzify_error_derivative(error_derivative_now, error_derivative_abs_now)
                        )
                    );
                    if ((error > -DEADZONE) && (error < DEADZONE)) begin
                        pd_output <= 32'sd0;  // 死区内不调整
                end
                else begin
                        pd_output <= (kp_adaptive * error) + (kd_adaptive * error_derivative);
                    end
                    error_last <= error;
                    debug_error <= error;
                    debug_error_derivative <= error_derivative;
                    debug_kp_adaptive <= kp_adaptive;
                    debug_kd_adaptive <= kd_adaptive;
                    debug_pd_output <= pd_output;
                    adjustment <= pd_output >>> 8;  
                    debug_adjustment <= pd_output >>> 8;  
                    debug_current_level <= exposure_level; 
                    new_level_signed <= $signed({1'b0, exposure_level}) + adjustment;
                    debug_new_level <= $signed({1'b0, exposure_level}) + adjustment;  
                    if (new_level_signed < EXPOSURE_LEVEL_MIN) begin
                        target_exposure_level <= EXPOSURE_LEVEL_MIN[15:0];
                        debug_target_level <= EXPOSURE_LEVEL_MIN[15:0];
                    end
                    else if (new_level_signed > EXPOSURE_LEVEL_MAX) begin
                        target_exposure_level <= EXPOSURE_LEVEL_MAX[15:0];
                        debug_target_level <= EXPOSURE_LEVEL_MAX[15:0];
                    end
                    else begin
                        target_exposure_level <= new_level_signed[15:0];  
                        debug_target_level <= new_level_signed[15:0];
                    end       
                    ae_state <= AE_UPDATE;
                end  // end of normal PD control
            end
            
            AE_UPDATE: begin
                // 平滑更新曝光等级
                // new_value = 0.75 * old_value + 0.25 * target_value
                exposure_level <= ((192 * exposure_level) + (64 * target_exposure_level)) >> 8;
                // 更新曝光等级调试输出
                debug_exposure_level <= exposure_level;                
                // 计算曝光时间
                if (exposure_level <= 16'd100) begin
                    ae_exposure_time <= exposure_level;  
                end
                else if (exposure_level >= 16'd1500) begin
                    ae_exposure_time <= EXPOSURE_MAX;    
                end
                else begin
                    ae_exposure_time <= 16'd100 + ((exposure_level - 16'd100) >>> 1);  // (level-100)/2 + 100
                end
                if (exposure_level <= 16'd50) begin
                    ae_analog_gain <= GAIN_MIN;  // 16 (1.0x)
                end
                else if (exposure_level >= 16'd1500) begin
                    ae_analog_gain <= GAIN_MAX;  // 96 (6.0x)
                end
                else begin
                    ae_analog_gain <= GAIN_MIN + ((exposure_level - 16'd50) / 16'd18);
                end
                if (ob_valid) begin
                    black_level_offset <= ob_black_level;
                end
                else begin
                    black_level_offset <= 8'd50;  
                end
                ae_update <= 1'b1;
                ae_state <= AE_IDLE;
            end
            
            default: ae_state <= AE_IDLE;
        endcase
    end
end

//----------------------------------------------------
// Stage 4: Output passthrough (1 clock delay)
//----------------------------------------------------
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_vsync <= 1'b0;
        out_href  <= 1'b0;
        out_r     <= 8'd0;
        out_g     <= 8'd0;
        out_b     <= 8'd0;
    end
    else begin
        out_vsync <= in_vsync;
        out_href  <= in_href;
        out_r     <= in_r;
        out_g     <= in_g;
        out_b     <= in_b;
    end
end

endmodule
