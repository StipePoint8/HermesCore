import Foundation

/// Verification happens in StoreKit before this policy is called. Never accept an exported entitlement.
public enum MembershipAccess {
    public static func validUntil(productID: String, allowedIDs: Set<String>, verified: Bool, revoked: Bool, upgraded: Bool, expiration: Date?, graceExpiration: Date? = nil, now: Date = Date()) -> Date? {
        guard verified, allowedIDs.contains(productID), !revoked, !upgraded else { return nil }
        return [expiration, graceExpiration].compactMap { $0 }.filter { $0 > now }.max()
    }
}
