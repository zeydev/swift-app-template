import Foundation

/// Pure rules shared by the store and the sync engine. No I/O, so they are unit tested.
public enum SyncRules {
  /// Edit clock in epoch ms: max(now, last observed + 1). A device with a clock far in the
  /// future cannot lock a record, because the next edit anywhere still moves past it.
  public static func nextEditClock(previous: Int64?, now: Int64 = nowMs()) -> Int64 {
    max(now, (previous ?? 0) + 1)
  }

  /// Last-write-wins: remote replaces local only with a strictly higher clock.
  /// A tie keeps local. No local row means remote wins.
  public static func remoteWins(localClock: Int64?, remoteClock: Int64) -> Bool {
    guard let localClock else { return true }
    return remoteClock > localClock
  }

  public static func nowMs() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }
}
