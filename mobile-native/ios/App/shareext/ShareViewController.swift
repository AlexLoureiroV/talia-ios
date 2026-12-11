import UIKit
import MobileCoreServices
import UniformTypeIdentifiers

// Receptor de la hoja de compartir de iOS para Doppel.
// Lee lo compartido y pregunta qué hacer:
//   💬 Enviar a Doppel   → /api/share (lo procesa el agente/modelo seleccionado)
//   📝 Guardar en notas  → /api/share con target "notes" (bloc compartido, sin agentes)
class ShareViewController: UIViewController {

  // Valores inyectados en la build por el script de CI
  let doppelBase = (Bundle.main.infoDictionary?["DOPPEL_BASE"] as? String) ?? "https://100.83.97.105:7531"
  let doppelToken = (Bundle.main.infoDictionary?["DOPPEL_TOKEN"] as? String) ?? ""

  private var sharedUrl: String?
  private var sharedText: String?
  private var sharedImage: (data: Data, ext: String)?
  private var loaded = false
  private var appeared = false
  private var presentedSheet = false

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .clear
    loadInput()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    appeared = true
    presentChoiceIfReady()
  }

  // MARK: - Lectura de lo compartido (en segundo plano)

  private func loadInput() {
    let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
    let providers = items.flatMap { $0.attachments ?? [] }
    guard !providers.isEmpty else { done(); return }

    let group = DispatchGroup()
    let lock = NSLock()
    var url: String?
    var text: String?
    var image: (data: Data, ext: String)?

    for p in providers {
      if p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
        group.enter()
        p.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
          lock.lock()
          if let u = item as? URL { url = u.absoluteString }
          else if let s = item as? String, let u = URL(string: s) { url = u.absoluteString }
          lock.unlock()
          group.leave()
        }
      }
      if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
        group.enter()
        p.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
          lock.lock()
          if text == nil {
            if let s = item as? String { text = s }
            else if let d = item as? Data, let s = String(data: d, encoding: .utf8) { text = s }
          }
          lock.unlock()
          group.leave()
        }
      }
      if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
        group.enter()
        p.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
          var found: (data: Data, ext: String)?
          if let data = item as? Data { found = (data, "png") }
          else if let img = item as? UIImage, let data = img.jpegData(compressionQuality: 0.85) { found = (data, "jpg") }
          else if let u = item as? URL, let data = try? Data(contentsOf: u) { found = (data, "jpg") }
          lock.lock()
          if image == nil { image = found }
          lock.unlock()
          group.leave()
        }
      }
    }

    // espera en segundo plano (máx. 8 s) sin bloquear la interfaz
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      _ = group.wait(timeout: .now() + 8)
      lock.lock()
      let u = url, t = text, i = image
      lock.unlock()
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.sharedUrl = u
        self.sharedText = t
        self.sharedImage = i
        self.loaded = true
        self.presentChoiceIfReady()
      }
    }
  }

  // MARK: - Elegir destino

  private func presentChoiceIfReady() {
    guard loaded, appeared, !presentedSheet else { return }
    presentedSheet = true

    let noteText = buildNoteText()
    let hasContent = !noteText.isEmpty || sharedImage != nil
    guard hasContent else { done(); return }

    let preview = noteText.isEmpty ? "🖼️ Imagen" : String(noteText.prefix(140))
    let sheet = UIAlertController(title: "Doppel", message: preview, preferredStyle: .actionSheet)

    sheet.addAction(UIAlertAction(title: "💬 Enviar a Doppel", style: .default) { [weak self] _ in
      self?.sendToChat()
    })
    if !noteText.isEmpty {
      sheet.addAction(UIAlertAction(title: "📝 Guardar en notas", style: .default) { [weak self] _ in
        self?.send(["message": noteText, "target": "notes"]) { ok in
          self?.finish(ok ? "✓ Guardado en Notas" : "⚠️ No se pudo conectar con Doppel")
        }
      })
    }
    sheet.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { [weak self] _ in
      self?.done()
    })
    // iPad: la hoja necesita un ancla
    if let pop = sheet.popoverPresentationController {
      pop.sourceView = view
      pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
      pop.permittedArrowDirections = []
    }
    present(sheet, animated: true)
  }

  // Texto para la nota: enlace + texto (si los dos existen y son distintos)
  private func buildNoteText() -> String {
    var parts: [String] = []
    if let t = sharedText?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { parts.append(t) }
    if let u = sharedUrl, !parts.contains(where: { $0.contains(u) }) { parts.append(u) }
    return parts.joined(separator: "\n")
  }

  private func sendToChat() {
    var message = ""
    var images: [[String: String]] = []
    if let u = sharedUrl { message = "Resume este enlace: \(u)" }
    else if let t = sharedText, !t.isEmpty { message = t }
    if let img = sharedImage {
      let b64 = img.data.base64EncodedString()
      let mime = img.ext == "png" ? "png" : "jpeg"
      images.append([
        "name": "compartida-\(Int(Date().timeIntervalSince1970)).\(img.ext)",
        "src": "data:image/\(mime);base64,\(b64)",
        "b64": b64,
      ])
      if message.isEmpty { message = "Imagen compartida desde el iPhone" }
    }
    var body: [String: Any] = ["message": message]
    if !images.isEmpty { body["images"] = images }
    send(body) { [weak self] ok in
      self?.finish(ok ? "✓ Enviado a Doppel" : "⚠️ No se pudo conectar con Doppel")
    }
  }

  // MARK: - Red

  func send(_ body: [String: Any], completion: @escaping (Bool) -> Void) {
    guard let url = URL(string: "\(doppelBase)/api/share?t=\(doppelToken)") else { completion(false); return }
    var req = URLRequest(url: url, timeoutInterval: 25)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try? JSONSerialization.data(withJSONObject: body)

    let session = URLSession(configuration: .ephemeral, delegate: SelfSignedTrust(), delegateQueue: nil)
    session.dataTask(with: req) { _, response, error in
      let code = (response as? HTTPURLResponse)?.statusCode ?? 0
      session.finishTasksAndInvalidate()
      DispatchQueue.main.async { completion(error == nil && (200..<300).contains(code)) }
    }.resume()
  }

  // MARK: - Cierre

  private func finish(_ message: String) {
    let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
    present(a, animated: true)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
      a.dismiss(animated: true) { self?.done() }
    }
  }

  func done() {
    extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
  }
}

// Certificados: los de `tailscale serve` (*.ts.net) son reales y se validan normal.
// Solo se acepta un certificado autofirmado cuando Doppel se usa por IP directa (https://100.x.x.x).
final class SelfSignedTrust: NSObject, URLSessionDelegate {
  func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                  completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
    let host = challenge.protectionSpace.host
    let isIp = host.split(separator: ".").count == 4 && host.split(separator: ".").allSatisfy { Int($0) != nil }
    guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
          isIp, let trust = challenge.protectionSpace.serverTrust else {
      completionHandler(.performDefaultHandling, nil); return
    }
    completionHandler(.useCredential, URLCredential(trust: trust))
  }
}
