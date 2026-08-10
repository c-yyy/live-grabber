import Foundation

/// 整体处理状态（解析 → 下载 → 转换 → 保存）
enum ProcessState: Equatable {
    case idle
    case parsing
    case preview
    case downloading
    case converting
    case saving
    case success
    case error

    var title: String {
        switch self {
        case .idle:       return "等待开始"
        case .parsing:    return "链接解析"
        case .preview:    return "解析完成"
        case .downloading: return "下载视频"
        case .converting: return "转换 Live Photo"
        case .saving:     return "保存到相册"
        case .success:    return "完成"
        case .error:      return "出错了"
        }
    }

    var stepIndex: Int {
        switch self {
        case .idle:       return 0
        case .parsing:    return 1
        case .preview:    return 1
        case .downloading: return 2
        case .converting: return 3
        case .saving:     return 4
        case .success:    return 5
        case .error:      return 0
        }
    }
}

/// Live Photo 转换阶段
enum ConvertPhase: String, CaseIterable {
    case extractingFrame = "提取关键帧"
    case writingJPEG     = "写入静态图"
    case exportingMOV    = "导出动态视频"

    var index: Int {
        switch self {
        case .extractingFrame: return 0
        case .writingJPEG:     return 1
        case .exportingMOV:    return 2
        }
    }
}

/// 步骤状态
enum StepState {
    case pending
    case active
    case done
}
