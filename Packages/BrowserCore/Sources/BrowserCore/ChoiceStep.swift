//
//  ChoiceStep.swift
//  BrowserCore
//
//  Left and Right on a Settings choice row change its value in place (after Nebula's adjustable
//  menu rows), so a speed or a zoom can be tried without opening its list.
//

public enum ChoiceStep {
    /// The choice `direction` (-1 Left, +1 Right) steps away from `current` among `count` choices,
    /// stopping at the ends: the choices are often a scale (Slow to Very Fast, 75% to 200%), where
    /// going round from the largest to the smallest would surprise. A value that matches no choice
    /// (`current` nil) starts from the first (Right) or the last (Left).
    public static func index(from current: Int?, count: Int, direction: Int) -> Int? {
        guard count > 0, direction != 0 else { return nil }
        guard let current, (0..<count).contains(current) else { return direction > 0 ? 0 : count - 1 }
        let next = min(count - 1, max(0, current + (direction > 0 ? 1 : -1)))
        return next == current ? nil : next
    }
}
