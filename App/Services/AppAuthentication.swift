import Foundation
import LocalAuthentication
import Security
import CommonCrypto

enum AppAuthentication {
    static func available(_ method:LockMethod)->Bool {
        if method == .password {return PasswordVault.exists}
        let ctx=LAContext()
        var error:NSError?
        if method == .device {return ctx.canEvaluatePolicy(.deviceOwnerAuthentication,error:&error)}
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:&error) else{return false}
        return method == .face ? ctx.biometryType == .faceID : ctx.biometryType == .touchID
    }
    static func authorize(_ method:LockMethod) async throws {
        guard method != .password else {throw NLFailure("请输入独立应用密码")}
        let ctx=LAContext()
        let policy:LAPolicy=method == .device ? .deviceOwnerAuthentication : .deviceOwnerAuthenticationWithBiometrics
        var error:NSError?
        guard ctx.canEvaluatePolicy(policy,error:&error) else {
            if let error{throw error};throw NLFailure("该验证方式不可用")
        }
        if method == .face && ctx.biometryType != .faceID {throw NLFailure("本机没有可用的面容 ID")}
        if method == .touch && ctx.biometryType != .touchID {throw NLFailure("本机没有可用的触控 ID")}
        if method != .device {ctx.localizedFallbackTitle=""} // no implicit system-passcode bypass
        guard try await ctx.evaluatePolicy(policy,localizedReason:"解锁 nailong 的个人数据") else {
            throw NLFailure("验证未通过")
        }
    }
}
enum PasswordVault {
    private struct Record:Codable {
        var salt:Data
        var digest:Data
        var attempts:Int=0
        var retryAfter:Date?=nil
    }
    private static let service="app.nailong.local-lock.v1"
    private static let rounds:UInt32=210_000
    private static var base:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"password-verifier"]
    }
    private static func raw() throws -> Data? {
        var q=base
        q[kSecReturnData as String]=true
        q[kSecMatchLimit as String]=kSecMatchLimitOne
        var result:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&result)
        if status==errSecItemNotFound{return nil}
        guard status==errSecSuccess,let data=result as? Data else{throw NLFailure("Keychain 读取失败（\(status)）")}
        return data
    }
    static var exists:Bool { (try? raw()) != nil }
    static func backup() throws -> Data? {try raw()}
    static func restore(_ data:Data?) throws {
        guard let data else {
            let status=SecItemDelete(base as CFDictionary)
            guard status==errSecSuccess || status==errSecItemNotFound else{throw NLFailure("Keychain 删除失败（\(status)）")}
            return
        }
        let update=[kSecValueData as String:data]
        let status=SecItemUpdate(base as CFDictionary,update as CFDictionary)
        if status==errSecItemNotFound {
            var q=base
            q[kSecValueData as String]=data
            q[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let added=SecItemAdd(q as CFDictionary,nil)
            guard added==errSecSuccess else{throw NLFailure("Keychain 写入失败（\(added)）")}
        }else if status != errSecSuccess {throw NLFailure("Keychain 更新失败（\(status)）")}
    }
    private static func derive(_ password:String,salt:Data)throws->Data {
        let bytes=Array(password.utf8)
        var result=[UInt8](repeating:0,count:32)
        let count=result.count
        let status:Int32=bytes.withUnsafeBytes { p in
            salt.withUnsafeBytes { s in
                result.withUnsafeMutableBytes { out in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                        p.bindMemory(to:Int8.self).baseAddress!,bytes.count,
                        s.bindMemory(to:UInt8.self).baseAddress!,salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),rounds,
                        out.bindMemory(to:UInt8.self).baseAddress!,count)
                }
            }
        }
        guard status==kCCSuccess else{throw NLFailure("密码派生失败")}
        return Data(result)
    }
    static func set(_ password:String)throws {
        guard password.count>=6,password.utf8.count<=256 else{throw NLFailure("密码至少 6 个字符，且不得超过 256 字节")}
        var salt=[UInt8](repeating:0,count:32)
        let size=salt.count
        let status=salt.withUnsafeMutableBytes{SecRandomCopyBytes(kSecRandomDefault,size,$0.baseAddress!)}
        guard status==errSecSuccess else{throw NLFailure("无法生成安全随机数")}
        let data=Data(salt)
        let record=Record(salt:data,digest:try derive(password,salt:data))
        try restore(NLJSON.encode(record))
    }
    static func verify(_ password:String)throws {
        guard let data=try raw() else{throw NLFailure("未设置独立密码；请选择其他已启用的方式")}
        var record=try NLJSON.decode(Record.self,data)
        if let time=record.retryAfter,time>Date() {
            throw NLFailure("尝试次数过多，请在 \(Int(ceil(time.timeIntervalSinceNow))) 秒后重试")
        }
        guard !password.isEmpty,password.utf8.count<=256,record.salt.count==32,record.digest.count==32 else{throw NLFailure("密码错误")}
        let actual=try derive(password,salt:record.salt)
        // Constant-time comparison for fixed-size digests.
        let diff=zip(actual,record.digest).reduce(UInt8(0)){$0 | ($1.0 ^ $1.1)}
        let good=actual.count==record.digest.count && diff==0
        if good {record.attempts=0;record.retryAfter=nil}
        else {
            record.attempts=min(30,record.attempts+1)
            if record.attempts>=5 {
                let delay=min(300,30 * (record.attempts-4))
                record.retryAfter=Date().addingTimeInterval(Double(delay))
            }
        }
        try restore(NLJSON.encode(record))
        guard good else{throw NLFailure("密码错误")}
    }
}
