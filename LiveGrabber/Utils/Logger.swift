import Foundation
import os.log

/// 日志工具
enum Logger {
    private static let subsystem = "com.livegrabber.app"
    private static let log = os.Logger(subsystem: subsystem, category: "LiveGrabber")

    static func debug(_ message: String) {
        log.debug("🔧 \(message, privacy: .public)")
    }

    static func info(_ message: String) {
        log.info("ℹ️ \(message, privacy: .public)")
    }

    static func warning(_ message: String) {
        log.warning("⚠️ \(message, privacy: .public)")
    }

    static func error(_ message: String) {
        log.error("❌ \(message, privacy: .public)")
    }
}
