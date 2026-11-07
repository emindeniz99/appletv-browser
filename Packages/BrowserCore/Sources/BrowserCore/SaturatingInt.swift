//
//  SaturatingInt.swift
//  BrowserCore
//
//  `Int(_: Double)` traps on NaN, on infinity and past Int's range. Numbers from a page, a media
//  file or a stored entry can be any of those, so they go through this instead.
//

extension Int {
    /// `value` rounded toward zero, with NaN as 0 and anything past Int's range as `Int.max` or
    /// `Int.min`.
    public init(saturating value: Double) {
        if value.isNaN {
            self = 0
        } else if value >= 0x1p63 {
            self = .max
        } else if value < -0x1p63 {
            self = .min
        } else {
            self = Int(value)
        }
    }
}
