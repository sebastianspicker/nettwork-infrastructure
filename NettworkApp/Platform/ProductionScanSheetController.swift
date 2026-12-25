#if os(iOS)
    @preconcurrency import AVFoundation
    import UIKit

    /// The full-screen wrapper of either camera implementation: a Cancel button, a status line, and a
    /// report when the user swipes the sheet away. Programmatic dismissal reports nothing.
    final class ScanSheetController: UINavigationController, UIAdaptivePresentationControllerDelegate {
        private let onClose: () -> Void
        private let statusLabel = UILabel()

        init(content: UIViewController, onClose: @escaping () -> Void) {
            self.onClose = onClose
            super.init(nibName: nil, bundle: nil)
            content.title = "Scan label"
            content.navigationItem.leftBarButtonItem = UIBarButtonItem(
                systemItem: .cancel, primaryAction: UIAction { _ in onClose() })
            viewControllers = [content]
            presentationController?.delegate = self
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            statusLabel.text = "Point the camera at a Nettwork label."
            statusLabel.font = .preferredFont(forTextStyle: .body)
            statusLabel.adjustsFontForContentSizeCategory = true
            statusLabel.numberOfLines = 0
            statusLabel.textAlignment = .center
            statusLabel.backgroundColor = .systemBackground
            statusLabel.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(statusLabel)
            NSLayoutConstraint.activate([
                statusLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
                statusLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
                statusLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            ])
        }

        func showStatus(_ message: String) {
            statusLabel.text = message
            UIAccessibility.post(notification: .announcement, argument: message)
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            onClose()
        }
    }

    /// Owns the camera preview for devices without the system data scanner.
    final class ScanPreviewController: UIViewController {
        private let previewLayer: AVCaptureVideoPreviewLayer

        init(session: AVCaptureSession) {
            previewLayer = AVCaptureVideoPreviewLayer(session: session)
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            previewLayer.videoGravity = .resizeAspectFill
            view.layer.addSublayer(previewLayer)
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            previewLayer.frame = view.bounds
        }
    }
#endif
