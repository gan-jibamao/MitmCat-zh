import UIKit

@MainActor
extension UIViewController {
    /// 把会话导出为指定格式并弹出系统分享面板（存到文件 / AirDrop / 微信…）。
    func presentSessionExport(
        _ session: CaptureSession,
        format: SessionExportFormat,
        sourceView: UIView? = nil,
        barButtonItem: UIBarButtonItem? = nil
    ) {
        guard let url = SessionExport.temporaryFile(for: session, format: format) else { return }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let barButtonItem {
            activity.popoverPresentationController?.barButtonItem = barButtonItem
        } else {
            let anchor = sourceView ?? view
            activity.popoverPresentationController?.sourceView = anchor
            activity.popoverPresentationController?.sourceRect = sourceView?.bounds
                ?? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(activity, animated: true)
    }

    /// 所有会话导出：同一套分享面板。
    func presentSessionExport(
        _ sessions: [CaptureSession],
        format: SessionExportFormat,
        sourceView: UIView? = nil,
        barButtonItem: UIBarButtonItem? = nil
    ) {
        guard let url = SessionExport.temporaryFile(for: sessions, format: format) else { return }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let barButtonItem {
            activity.popoverPresentationController?.barButtonItem = barButtonItem
        } else {
            let anchor = sourceView ?? view
            activity.popoverPresentationController?.sourceView = anchor
            activity.popoverPresentationController?.sourceRect = sourceView?.bounds
                ?? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(activity, animated: true)
    }
}

enum SessionExportMenu {
    /// 「导出」子菜单：HAR / JSON / ZIP。
    static func exportMenu(for session: CaptureSession, handler: @escaping (SessionExportFormat) -> Void) -> UIMenu {
        let actions = SessionExportFormat.allCases.map { format in
            UIAction(title: format.menuTitle, image: UIImage(systemName: format.iconName)) { _ in
                handler(format)
            }
        }
        return UIMenu(title: "导出", image: UIImage(systemName: "square.and.arrow.up"), children: actions)
    }
}
