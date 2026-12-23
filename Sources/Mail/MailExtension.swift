import MailKit
import os

/// 맥 메일 앱 확장. 메일 앱이 보내기 직전에 넘겨주는 원본에서 풀어진 첨부 이름만 합쳐 돌려준다.
/// 메일 내용은 어디에도 적거나 보내지 않는다. 기록에는 고친 첨부 수만 남긴다
let log = Logger(subsystem: "com.seisalab.hangulkeeper", category: "mail")

final class MailExtension: NSObject, MEExtension {
  func handlerForMessageSecurity() -> MEMessageSecurityHandler { Outgoing.shared }
}

final class Outgoing: NSObject, MEMessageSecurityHandler {
  static let shared = Outgoing()
  /// 메일 앱은 서명하거나 암호화한 메일이라고 해야 돌려준 원본을 쓴다. 그래서 서명할 수 있다고 답한다.
  /// 서명을 붙이지는 않으므로 받는 사람에게는 보통 메일로 간다. 쓰는 창에는 제목 옆에 체크 표시가 생기고, 그것을 끄면 고치지 않는다
  func getEncodingStatus(for message: MEMessage, composeContext: MEComposeContext, completionHandler: @escaping (MEOutgoingMessageEncodingStatus) -> Void) {
    completionHandler(MEOutgoingMessageEncodingStatus(canSign: true, canEncrypt: false, securityError: nil, addressesFailingEncryption: []))
  }
  /// 고칠 이름이 없으면 아무것도 돌려주지 않는다. 그러면 메일 앱이 원래 원본을 그대로 보낸다
  func encode(_ message: MEMessage, composeContext: MEComposeContext, completionHandler: @escaping (MEMessageEncodingResult) -> Void) {
    let r = composeContext.shouldSign ? message.rawData.map(MailNames.fix) : nil
    log.notice("고친 첨부 \(r?.count ?? 0, privacy: .public)")
    let m = r.flatMap { $0.count > 0 ? MEEncodedOutgoingMessage(rawData: $0.data, isSigned: true, isEncrypted: false) : nil }
    completionHandler(MEMessageEncodingResult(encodedMessage: m, signingError: nil, encryptionError: nil))
  }
  func decodedMessage(forMessageData data: Data) -> MEDecodedMessage? { nil }
  func extensionViewController(signers messageSigners: [MEMessageSigner]) -> MEExtensionViewController? { nil }
  func extensionViewController(messageContext context: Data) -> MEExtensionViewController? { nil }
  func primaryActionClicked(forMessageContext context: Data, completionHandler: @escaping (MEExtensionViewController?) -> Void) { completionHandler(nil) }
}
