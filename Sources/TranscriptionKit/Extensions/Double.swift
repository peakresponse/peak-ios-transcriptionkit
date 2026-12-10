//
//  Double.swift
//  TranscriptionKit
//
//  Created by Francis Li on 9/18/26.
//

import Foundation

extension Double {
    public func asTimeIntervalString() -> String {
        // round once up front so fields can't overflow (e.g. "60:59")
        let totalSeconds = Int(max(0, self).rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
