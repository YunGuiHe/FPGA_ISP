# FPGA ISP 图像处理算法

本项目实现了基于FPGA的ISP（图像信号处理器）算法模块。

## 模块说明

### 1. AE（自动曝光）
- `VIP_AE_To_I2C_Bridge.v` - 自动曝光控制到I2C总线的桥接模块
- `VIP_Auto_Exposure_PID.v` - 基于PID算法的自动曝光控制模块

### 2. AWB（自动白平衡）
- `Reciprocal_LUT.v` - 倒数查找表模块
- `VIP_Auto_White_Balance_Fixed.v` - 自动白平衡定点算法实现

### 3. Bayer2RGB（去马赛克）
- `VIP_RAW8_RGB888.v` - Bayer格式转RGB888主模块
- `VIP_RAW8_RGB888_bilinear_backup.v` - 双线性插值算法备份版本
- `VIP_Matrix_Generate_3X3_8Bit.v` - 3x3矩阵生成模块
- `Line_Shift_RAM_8Bit.v` - 8位行移位RAM模块

### 4. BoundCrop（边界裁剪）
- `FrameBoundCrop.v` - 图像帧边界裁剪模块

### 5. DefectCorrection（坏点校正）
- `VIP_RGB_Defect_Correction.v` - RGB图像坏点校正模块

### 6. Denoise（降噪）
- `VIP_Adaptive_Denoise.v` - 自适应降噪算法
- `VIP_Bilateral_Denoise.v` - 双边滤波降噪算法
- `VIP_Adaptive_Bilateral_Gaussian_Fusion.v` - 自适应双边高斯融合降噪

### 7. Dim（亮度处理）
- `RGB2HSV_Correct.v` - RGB到HSV色彩空间转换与校正
- `RGB2YUV_Optimized.v` - RGB到YUV色彩空间转换优化版本
- `SpecularRemoval_Smooth_V4.v` - 镜面反射去除平滑算法V4版本
- `SpecularRemoval_Smooth_V41.v` - 镜面反射去除平滑算法V4.1版本
- `SpecularRemoval_Smooth_V7.v` - 镜面反射去除平滑算法V7版本

### 8. Gamma（伽马校正）
- `VIP_Gamma.v` - Gamma曲线校正模块

### 9. MeanFilter（均值滤波）
- `VIP_Mean_Filter_3x3.v` - 3x3均值滤波器

### 10. OB_Statistics（光学黑统计）
- `VIP_OB_Statistics.v` - 光学黑电平统计模块

### 11. Sharpening（锐化）
- `VIP_Sharpening.v` - 图像锐化处理模块

## 顶层文件
- `VIP_RAW8_RGB888.v` - 顶层RAW8转RGB888模块
- `FrameBoundCrop.v` - 顶层边界裁剪模块
- `delay_reg.v` - 通用延迟寄存器模块
- `Line_Shift_RAM_8Bit.v` - 8位行缓存模块
- `VIP_Matrix_Generate_3X3_8Bit.v` - 3x3窗口矩阵生成模块

## ISP处理流程

典型的图像处理流程如下：
```
RAW图像输入 → OB统计 → 坏点校正 → Bayer转RGB → 自动白平衡(AWB) → 
降噪 → 锐化 → Gamma校正 → 色彩空间转换 → 边界裁剪 → 输出
              ↑
              └── 自动曝光(AE)反馈控制
```

## 说明
- 所有模块均为Verilog HDL实现
- 支持8位RAW和24位RGB888图像格式
- 包含多种图像增强和校正算法

