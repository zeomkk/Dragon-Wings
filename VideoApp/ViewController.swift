import UIKit
import WebKit

final class ViewController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler, UITextFieldDelegate {
    private var webView: WKWebView!
    private let urlField = UITextField()
    private let activityIndicator = UIActivityIndicatorView(style: .large)
    private var lastDetectedVideoURL: String?

    override func loadView() {
        view = UIView()
        view.backgroundColor = .systemBackground

        let controller = WKUserContentController()
        controller.add(self, name: "videoHandler")

        let scriptSource = """
        (() => {
          function send(url) {
            if (!url) return;
            try { window.webkit.messageHandlers.videoHandler.postMessage(url); } catch (_) {}
          }

          function checkForVideos() {
            document.querySelectorAll('video').forEach(v => {
              send(v.currentSrc || v.src);
              v.querySelectorAll('source').forEach(s => send(s.src));
            });
            document.querySelectorAll('a[href$=".mp4"], a[href*=".m3u8"]').forEach(a => send(a.href));
          }

          const observer = new MutationObserver(checkForVideos);
          observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true });
          window.addEventListener('load', checkForVideos);
          setInterval(checkForVideos, 2500);
          checkForVideos();
        })();
        """
        controller.addUserScript(WKUserScript(source: scriptSource, injectionTime: .atDocumentEnd, forMainFrameOnly: false))

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.allowsBackForwardNavigationGestures = true

        setupUI()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        loadInitialURL()
    }

    private func setupUI() {
        urlField.placeholder = "https://example.com"
        urlField.borderStyle = .roundedRect
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        urlField.keyboardType = .URL
        urlField.returnKeyType = .go
        urlField.delegate = self

        let goButton = UIButton(type: .system)
        goButton.setTitle("Go", for: .normal)
        goButton.addTarget(self, action: #selector(goTapped), for: .touchUpInside)

        let backButton = UIButton(type: .system)
        backButton.setTitle("←", for: .normal)
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)

        let controls = UIStackView(arrangedSubviews: [backButton, urlField, goButton])
        controls.axis = .horizontal
        controls.spacing = 8
        controls.translatesAutoresizingMaskIntoConstraints = false

        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        activityIndicator.hidesWhenStopped = true

        view.addSubview(controls)
        view.addSubview(webView)
        view.addSubview(activityIndicator)

        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            controls.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            controls.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            backButton.widthAnchor.constraint(equalToConstant: 36),
            goButton.widthAnchor.constraint(equalToConstant: 48),

            webView.topAnchor.constraint(equalTo: controls.bottomAnchor, constant: 8),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            activityIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            activityIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    private func loadInitialURL() {
        loadURLString("https://serienstream.me")
    }

    private func loadURLString(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        guard let url = URL(string: text) else { return }
        urlField.text = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    @objc private func goTapped() {
        loadURLString(urlField.text ?? "")
    }

    @objc private func backTapped() {
        if webView.canGoBack { webView.goBack() }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        goTapped()
        return true
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        activityIndicator.startAnimating()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        activityIndicator.stopAnimating()
        urlField.text = webView.url?.absoluteString
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        activityIndicator.stopAnimating()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        activityIndicator.stopAnimating()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "videoHandler", let urlString = message.body as? String, !urlString.isEmpty else { return }
        guard urlString != lastDetectedVideoURL else { return }
        lastDetectedVideoURL = urlString
        presentDownloadPrompt(for: urlString)
    }

    private func presentDownloadPrompt(for urlString: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Video gefunden", message: urlString, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "Download", style: .default) { [weak self] _ in
            self?.downloadVideo(urlString: urlString)
        })
        alert.addAction(UIAlertAction(title: "Abbrechen", style: .cancel))
        present(alert, animated: true)
    }

    private func downloadVideo(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        activityIndicator.startAnimating()
        URLSession.shared.downloadTask(with: url) { [weak self] tempURL, response, error in
            guard let self else { return }
            DispatchQueue.main.async {
                self.activityIndicator.stopAnimating()
                guard let tempURL, error == nil else { return }
                self.showShareSheet(url: tempURL)
            }
        }.resume()
    }

    private func showShareSheet(url: URL) {
        let activityVC = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 20, width: 1, height: 1)
        }
        present(activityVC, animated: true)
    }

    deinit {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "videoHandler")
    }
}
