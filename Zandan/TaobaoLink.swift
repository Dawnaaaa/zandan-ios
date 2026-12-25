import Foundation
import UIKit

/// 淘宝分享文本解析失败的明确原因（不做静默失败，也不伪造结果）
enum TaobaoLinkError: Error {
    case empty
    case noLinkFound
    case taokoulingOnly
    case requestFailed(String)
    case notProductPage(String)

    var message: String {
        switch self {
        case .empty:
            return "粘贴内容为空，请粘贴淘宝分享文本。"
        case .noLinkFound:
            return "没找到链接。请粘贴包含 https:// 的淘宝分享文本，或在淘宝里「分享 → 复制链接」后再粘贴。"
        case .taokoulingOnly:
            return "这段文本里只有淘口令（￥…￥），淘口令无法直接解析成链接。请在淘宝打开该商品 → 分享 → 复制链接，再粘贴。"
        case .requestFailed(let reason):
            return "解析失败：\(reason)。请检查网络后重试，或直接粘贴完整商品链接。"
        case .notProductPage(let host):
            return "解析到的地址不是淘宝/天猫商品页（\(host)）。请确认粘贴的是商品链接，而不是店铺或活动页。"
        }
    }
}

enum TaobaoLinkResolver {
    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25
        configuration.httpAdditionalHeaders = ["User-Agent": userAgent]
        return URLSession(configuration: configuration)
    }()

    private static let urlPattern = "https?://[^\\s，。；、）】》\"'“”‘’]+"
    private static let bareDomainPattern = "(?:[A-Za-z0-9-]+\\.)*(?:tb\\.cn|taobao\\.com|tmall\\.com)/[^\\s，。；、）】》\"'“”‘’]*"

    /// 从混排文本（含淘口令、短链、完整链接）里提取第一个候选链接
    static func extractLink(from text: String) -> URL? {
        let source = text as NSString
        let fullRange = NSRange(location: 0, length: source.length)

        for pattern in [urlPattern, bareDomainPattern] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, options: [], range: fullRange) else { continue }

            var candidate = trimTrailingPunctuation(source.substring(with: match.range))
            if !candidate.lowercased().hasPrefix("http") {
                candidate = "https://" + candidate
            }
            if let url = URL(string: candidate) {
                return url
            }
        }
        return nil
    }

    /// 粘贴文本 -> 真实商品链接（自动跟随短链重定向）
    static func resolve(fromPaste text: String, completion: @escaping (Result<URL, TaobaoLinkError>) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.failure(.empty))
            return
        }

        guard let candidate = extractLink(from: trimmed) else {
            completion(.failure(looksLikeTaokouling(trimmed) ? .taokoulingOnly : .noLinkFound))
            return
        }

        followRedirects(from: candidate, completion: completion)
    }

    private static func followRedirects(from url: URL, completion: @escaping (Result<URL, TaobaoLinkError>) -> Void) {
        let finish: (Result<URL, TaobaoLinkError>) -> Void = { result in
            DispatchQueue.main.async {
                completion(result)
            }
        }

        let task = session.dataTask(with: url) { _, response, error in
            if let error = error {
                finish(.failure(.requestFailed(error.localizedDescription)))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                finish(.failure(.requestFailed("没有收到 HTTP 响应")))
                return
            }
            guard (200...399).contains(http.statusCode) else {
                finish(.failure(.requestFailed("HTTP \(http.statusCode)")))
                return
            }

            let finalURL = http.url ?? url
            guard isProductURL(finalURL) else {
                finish(.failure(.notProductPage(finalURL.host ?? finalURL.absoluteString)))
                return
            }
            finish(.success(finalURL))
        }
        task.resume()
    }

    private static func isProductURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let isTaobaoDomain = host.hasSuffix("taobao.com") || host.hasSuffix("tmall.com")
        guard isTaobaoDomain else { return false }
        let lowerPath = url.path.lowercased()
        // 登录页、活动页、App 下载页都视为无效
        let blockedPathHints = ["login", "market", "download"]
        return !blockedPathHints.contains(where: { lowerPath.contains($0) })
    }

    private static func looksLikeTaokouling(_ text: String) -> Bool {
        text.contains("￥") || text.contains("¥") || text.contains("淘口令")
    }

    private static func trimTrailingPunctuation(_ text: String) -> String {
        let junk: Set<Character> = [",", ".", ";", ":", ")", "]", "}", ">",
                                    "，", "。", "；", "：", "、", "）", "】", "》",
                                    "\"", "'", "”", "’", "！", "!"]
        var value = text
        while let last = value.last, junk.contains(last) {
            value.removeLast()
        }
        return value
    }
}

/// 打开 / 复制商品链接：优先淘宝 App（taobao://），失败回落 https
enum TaobaoOpener {
    static func webURL(for link: String) -> URL? {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return URL(string: trimmed)
        }
        if trimmed.lowercased().hasPrefix("taobao://") {
            let rest = String(trimmed.dropFirst("taobao://".count))
            return URL(string: "https://" + rest)
        }
        return URL(string: "https://" + trimmed)
    }

    /// 与网页版 buildJumpUrl 一致：把 https:// 换成 taobao://
    static func taobaoAppURL(for link: String) -> URL? {
        guard let web = webURL(for: link)?.absoluteString,
              let schemeRange = web.range(of: "://") else { return nil }
        let rest = String(web[schemeRange.lowerBound...])
        return URL(string: "taobao" + rest)
    }

    static func open(_ link: String) {
        guard let web = webURL(for: link) else { return }

        if let appURL = taobaoAppURL(for: link), UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL, options: [:]) { success in
                if !success {
                    UIApplication.shared.open(web, options: [:], completionHandler: nil)
                }
            }
        } else {
            // 没装淘宝或 scheme 打不开时，回落浏览器打开 https 链接
            UIApplication.shared.open(web, options: [:], completionHandler: nil)
        }
    }

    static func copy(_ link: String) {
        guard let web = webURL(for: link) else { return }
        UIPasteboard.general.string = web.absoluteString
    }

    static func displayText(_ link: String) -> String {
        guard let url = webURL(for: link) else { return link }
        let host = url.host ?? ""
        let text = host + url.path
        return text.isEmpty ? link : text
    }
}
