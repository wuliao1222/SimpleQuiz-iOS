import SwiftUI
import UIKit

/// 用于驱动 `.sheet(item:)` 的可分享文件包装
struct ShareFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// 包装系统原生 UIActivityViewController（兼容 iPhone 与 iPad）
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        return vc
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
