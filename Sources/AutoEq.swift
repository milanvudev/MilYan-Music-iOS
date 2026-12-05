import Foundation

// MARK: - AutoEq headphone correction profiles
// Parametric EQ data from https://github.com/jaakkopasanen/AutoEq (MIT License).
// Copyright (c) Jaakko Pasanen and contributors. Used with permission under the MIT license.

/// Một filter tham số của AutoEq: peaking / low-shelf / high-shelf (RBJ biquad).
struct AutoEqFilter {
    enum Kind { case peaking, lowShelf, highShelf }
    let kind: Kind
    let freq: Double
    let gainDB: Double
    let q: Double
}

/// Profile hiệu chỉnh cho một mẫu tai nghe — sinh từ results/oratory1990 của AutoEq.
struct AutoEqProfile {
    enum Kind { case overEar, inEar }
    let id: String
    let name: String
    let kind: Kind
    let preampDB: Double
    let filters: [AutoEqFilter]
    var preampGain: Double { return pow(10.0, preampDB / 20.0) }
}

enum AutoEq {
    static let all: [AutoEqProfile] = [
        AutoEqProfile(id: "autoeq.anker.soundcore.liberty.air.2", name: "Anker Soundcore Liberty Air 2", kind: .inEar, preampDB: -3.2, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -5.0, q: 0.70), AutoEqFilter(kind: .peaking, freq: 2225.0, gainDB: 3.5, q: 1.00), AutoEqFilter(kind: .peaking, freq: 152.0, gainDB: -5.3, q: 2.31), AutoEqFilter(kind: .peaking, freq: 3717.0, gainDB: -3.6, q: 1.41), AutoEqFilter(kind: .peaking, freq: 836.0, gainDB: 2.0, q: 0.76), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -5.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 6812.0, gainDB: 1.3, q: 2.53), AutoEqFilter(kind: .peaking, freq: 110.0, gainDB: 1.8, q: 5.94), AutoEqFilter(kind: .peaking, freq: 130.0, gainDB: -1.8, q: 6.00), AutoEqFilter(kind: .peaking, freq: 86.0, gainDB: 0.4, q: 1.37)
        ]),
        AutoEqProfile(id: "autoeq.beyerdynamic.blue.byrd", name: "Beyerdynamic Blue Byrd", kind: .inEar, preampDB: -6.4, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 6.5, q: 0.70), AutoEqFilter(kind: .peaking, freq: 2088.0, gainDB: 3.4, q: 1.89), AutoEqFilter(kind: .peaking, freq: 288.0, gainDB: -3.6, q: 0.49), AutoEqFilter(kind: .peaking, freq: 6000.0, gainDB: -4.7, q: 4.07), AutoEqFilter(kind: .peaking, freq: 956.0, gainDB: 3.6, q: 1.04), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: 4.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 62.0, gainDB: 0.8, q: 3.14), AutoEqFilter(kind: .peaking, freq: 113.0, gainDB: -0.4, q: 1.73), AutoEqFilter(kind: .peaking, freq: 3520.0, gainDB: -0.7, q: 4.42), AutoEqFilter(kind: .peaking, freq: 6942.0, gainDB: -1.1, q: 4.51)
        ]),
        AutoEqProfile(id: "autoeq.bose.quietcomfort.20", name: "Bose QuietComfort 20", kind: .inEar, preampDB: -7.1, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 3.6, q: 0.70), AutoEqFilter(kind: .peaking, freq: 154.0, gainDB: -2.1, q: 0.18), AutoEqFilter(kind: .peaking, freq: 888.0, gainDB: 5.7, q: 1.32), AutoEqFilter(kind: .peaking, freq: 1798.0, gainDB: -5.3, q: 2.41), AutoEqFilter(kind: .peaking, freq: 5947.0, gainDB: 4.8, q: 3.69), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: 7.1, q: 0.70), AutoEqFilter(kind: .peaking, freq: 4134.0, gainDB: -3.1, q: 4.32), AutoEqFilter(kind: .peaking, freq: 37.0, gainDB: -1.0, q: 2.29), AutoEqFilter(kind: .peaking, freq: 209.0, gainDB: 0.3, q: 1.78), AutoEqFilter(kind: .peaking, freq: 60.0, gainDB: 0.6, q: 2.44)
        ]),
        AutoEqProfile(id: "autoeq.etymotic.er4xr", name: "Etymotic ER4XR", kind: .inEar, preampDB: -6.0, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 5.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 6978.0, gainDB: 6.4, q: 1.06), AutoEqFilter(kind: .peaking, freq: 1623.0, gainDB: -3.6, q: 0.52), AutoEqFilter(kind: .peaking, freq: 164.0, gainDB: -1.4, q: 0.59), AutoEqFilter(kind: .peaking, freq: 806.0, gainDB: 2.6, q: 1.14), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: 1.3, q: 0.70), AutoEqFilter(kind: .peaking, freq: 7344.0, gainDB: -1.2, q: 6.00), AutoEqFilter(kind: .peaking, freq: 6183.0, gainDB: 1.0, q: 5.99), AutoEqFilter(kind: .peaking, freq: 4894.0, gainDB: -0.6, q: 4.37), AutoEqFilter(kind: .peaking, freq: 1333.0, gainDB: -0.2, q: 4.02)
        ]),
        AutoEqProfile(id: "autoeq.jabra.elite.7.pro", name: "Jabra Elite 7 Pro", kind: .inEar, preampDB: -3.6, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -1.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 408.0, gainDB: 4.1, q: 0.90), AutoEqFilter(kind: .peaking, freq: 1811.0, gainDB: -1.6, q: 1.39), AutoEqFilter(kind: .peaking, freq: 7597.0, gainDB: -3.7, q: 2.22), AutoEqFilter(kind: .peaking, freq: 237.0, gainDB: -1.4, q: 1.42), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -2.1, q: 0.70), AutoEqFilter(kind: .peaking, freq: 44.0, gainDB: 1.3, q: 2.51), AutoEqFilter(kind: .peaking, freq: 3670.0, gainDB: 1.2, q: 3.32), AutoEqFilter(kind: .peaking, freq: 69.0, gainDB: -0.8, q: 3.39), AutoEqFilter(kind: .peaking, freq: 2591.0, gainDB: -0.7, q: 3.93)
        ]),
        AutoEqProfile(id: "autoeq.moondrop.chu", name: "Moondrop Chu", kind: .inEar, preampDB: -2.2, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 0.8, q: 0.70), AutoEqFilter(kind: .peaking, freq: 8728.0, gainDB: 2.3, q: 2.40), AutoEqFilter(kind: .peaking, freq: 660.0, gainDB: 1.2, q: 1.92), AutoEqFilter(kind: .peaking, freq: 165.0, gainDB: -1.2, q: 1.08), AutoEqFilter(kind: .peaking, freq: 69.0, gainDB: 1.7, q: 1.26), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -2.5, q: 0.70), AutoEqFilter(kind: .peaking, freq: 1470.0, gainDB: -1.1, q: 1.68), AutoEqFilter(kind: .peaking, freq: 942.0, gainDB: 0.7, q: 2.78), AutoEqFilter(kind: .peaking, freq: 4153.0, gainDB: 0.6, q: 3.72), AutoEqFilter(kind: .peaking, freq: 2772.0, gainDB: -0.5, q: 3.46)
        ]),
        AutoEqProfile(id: "autoeq.samsung.galaxy.buds2.pro", name: "Samsung Galaxy Buds2 Pro", kind: .inEar, preampDB: -2.3, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -2.3, q: 0.70), AutoEqFilter(kind: .peaking, freq: 7526.0, gainDB: 2.2, q: 2.78), AutoEqFilter(kind: .peaking, freq: 266.0, gainDB: -0.8, q: 1.35), AutoEqFilter(kind: .peaking, freq: 3426.0, gainDB: -2.3, q: 3.70), AutoEqFilter(kind: .peaking, freq: 64.0, gainDB: 2.2, q: 1.18), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -3.8, q: 0.70), AutoEqFilter(kind: .peaking, freq: 8817.0, gainDB: 1.6, q: 2.28), AutoEqFilter(kind: .peaking, freq: 2283.0, gainDB: 1.2, q: 3.75), AutoEqFilter(kind: .peaking, freq: 4955.0, gainDB: -1.2, q: 5.11), AutoEqFilter(kind: .peaking, freq: 977.0, gainDB: 1.0, q: 5.18)
        ]),
        AutoEqProfile(id: "autoeq.sennheiser.ie.200", name: "Sennheiser IE 200", kind: .inEar, preampDB: -4.3, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 0.3, q: 0.70), AutoEqFilter(kind: .peaking, freq: 4135.0, gainDB: 4.3, q: 1.83), AutoEqFilter(kind: .peaking, freq: 1520.0, gainDB: -1.9, q: 1.99), AutoEqFilter(kind: .peaking, freq: 180.0, gainDB: -1.2, q: 1.14), AutoEqFilter(kind: .peaking, freq: 67.0, gainDB: 1.0, q: 1.34), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -6.1, q: 0.70), AutoEqFilter(kind: .peaking, freq: 727.0, gainDB: 0.8, q: 1.79), AutoEqFilter(kind: .peaking, freq: 5480.0, gainDB: 1.2, q: 3.96), AutoEqFilter(kind: .peaking, freq: 1154.0, gainDB: -0.6, q: 3.44), AutoEqFilter(kind: .peaking, freq: 2978.0, gainDB: 0.4, q: 3.96)
        ]),
        AutoEqProfile(id: "autoeq.shure.se215", name: "Shure SE215", kind: .inEar, preampDB: -5.7, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 0.3, q: 0.70), AutoEqFilter(kind: .peaking, freq: 174.0, gainDB: -4.6, q: 0.68), AutoEqFilter(kind: .peaking, freq: 811.0, gainDB: 3.1, q: 1.42), AutoEqFilter(kind: .peaking, freq: 3430.0, gainDB: 3.8, q: 4.37), AutoEqFilter(kind: .peaking, freq: 6943.0, gainDB: 5.4, q: 2.76), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: 3.8, q: 0.70), AutoEqFilter(kind: .peaking, freq: 5725.0, gainDB: 8.1, q: 1.13), AutoEqFilter(kind: .peaking, freq: 5056.0, gainDB: -10.9, q: 2.93), AutoEqFilter(kind: .peaking, freq: 7269.0, gainDB: -6.3, q: 3.47), AutoEqFilter(kind: .peaking, freq: 2278.0, gainDB: -2.1, q: 2.94)
        ]),
        AutoEqProfile(id: "autoeq.sony.wf.1000xm3", name: "Sony WF-1000XM3", kind: .inEar, preampDB: -3.9, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 4.2, q: 0.70), AutoEqFilter(kind: .peaking, freq: 121.0, gainDB: -3.6, q: 0.55), AutoEqFilter(kind: .peaking, freq: 4159.0, gainDB: 2.2, q: 2.21), AutoEqFilter(kind: .peaking, freq: 7193.0, gainDB: 2.5, q: 3.75), AutoEqFilter(kind: .peaking, freq: 925.0, gainDB: 1.4, q: 2.39), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -4.6, q: 0.70), AutoEqFilter(kind: .peaking, freq: 8983.0, gainDB: 2.0, q: 2.67), AutoEqFilter(kind: .peaking, freq: 1941.0, gainDB: 1.2, q: 2.99), AutoEqFilter(kind: .peaking, freq: 2602.0, gainDB: -0.8, q: 4.48), AutoEqFilter(kind: .peaking, freq: 991.0, gainDB: -0.3, q: 3.35)
        ]),
        AutoEqProfile(id: "autoeq.sony.wf.1000xm4", name: "Sony WF-1000XM4", kind: .inEar, preampDB: -7.5, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -0.6, q: 0.70), AutoEqFilter(kind: .peaking, freq: 176.0, gainDB: -4.2, q: 0.60), AutoEqFilter(kind: .peaking, freq: 9973.0, gainDB: 3.7, q: 1.01), AutoEqFilter(kind: .peaking, freq: 6316.0, gainDB: 4.4, q: 0.91), AutoEqFilter(kind: .peaking, freq: 498.0, gainDB: -1.4, q: 1.46), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: 3.7, q: 0.70), AutoEqFilter(kind: .peaking, freq: 1732.0, gainDB: 1.2, q: 2.28), AutoEqFilter(kind: .peaking, freq: 3942.0, gainDB: -0.8, q: 3.10), AutoEqFilter(kind: .peaking, freq: 978.0, gainDB: -0.3, q: 1.49), AutoEqFilter(kind: .peaking, freq: 38.0, gainDB: -0.2, q: 2.02)
        ]),
        AutoEqProfile(id: "autoeq.sony.wf.1000xm5", name: "Sony WF-1000XM5", kind: .inEar, preampDB: -2.6, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 5.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 68.0, gainDB: -4.8, q: 0.27), AutoEqFilter(kind: .peaking, freq: 1377.0, gainDB: 2.6, q: 0.31), AutoEqFilter(kind: .peaking, freq: 1806.0, gainDB: -3.5, q: 1.16), AutoEqFilter(kind: .peaking, freq: 6875.0, gainDB: 1.8, q: 3.49), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: 2.3, q: 0.70), AutoEqFilter(kind: .peaking, freq: 3757.0, gainDB: 0.3, q: 2.56), AutoEqFilter(kind: .peaking, freq: 5057.0, gainDB: -0.7, q: 5.70), AutoEqFilter(kind: .peaking, freq: 449.0, gainDB: 0.3, q: 4.15), AutoEqFilter(kind: .peaking, freq: 677.0, gainDB: -0.2, q: 2.75)
        ]),
        AutoEqProfile(id: "autoeq.akg.k371", name: "AKG K371", kind: .overEar, preampDB: -5.6, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -2.7, q: 0.70), AutoEqFilter(kind: .peaking, freq: 182.0, gainDB: -2.3, q: 1.23), AutoEqFilter(kind: .peaking, freq: 4038.0, gainDB: 5.0, q: 3.60), AutoEqFilter(kind: .peaking, freq: 67.0, gainDB: 3.1, q: 1.41), AutoEqFilter(kind: .peaking, freq: 1066.0, gainDB: -0.8, q: 2.57), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: 2.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 5564.0, gainDB: -1.6, q: 3.89), AutoEqFilter(kind: .peaking, freq: 4232.0, gainDB: 0.9, q: 5.03), AutoEqFilter(kind: .peaking, freq: 524.0, gainDB: 0.3, q: 1.66), AutoEqFilter(kind: .peaking, freq: 2048.0, gainDB: 0.5, q: 4.67)
        ]),
        AutoEqProfile(id: "autoeq.akg.k712", name: "AKG K712", kind: .overEar, preampDB: -5.8, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 6.9, q: 0.70), AutoEqFilter(kind: .peaking, freq: 143.0, gainDB: -3.6, q: 0.23), AutoEqFilter(kind: .peaking, freq: 1217.0, gainDB: 5.0, q: 1.43), AutoEqFilter(kind: .peaking, freq: 3049.0, gainDB: 4.8, q: 3.18), AutoEqFilter(kind: .peaking, freq: 2178.0, gainDB: -3.4, q: 3.30), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -0.3, q: 0.70), AutoEqFilter(kind: .peaking, freq: 5868.0, gainDB: -2.6, q: 5.87), AutoEqFilter(kind: .peaking, freq: 67.0, gainDB: -0.6, q: 1.75), AutoEqFilter(kind: .peaking, freq: 157.0, gainDB: 0.9, q: 1.87), AutoEqFilter(kind: .peaking, freq: 243.0, gainDB: -0.5, q: 2.27)
        ]),
        AutoEqProfile(id: "autoeq.anker.soundcore.space.q45.anc.on", name: "Anker Soundcore Space Q45 (ANC on)", kind: .overEar, preampDB: -5.5, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -6.2, q: 0.70), AutoEqFilter(kind: .peaking, freq: 3333.0, gainDB: 5.7, q: 3.43), AutoEqFilter(kind: .peaking, freq: 1078.0, gainDB: -2.8, q: 1.51), AutoEqFilter(kind: .peaking, freq: 125.0, gainDB: -2.5, q: 3.06), AutoEqFilter(kind: .peaking, freq: 8062.0, gainDB: 3.6, q: 2.99), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -3.6, q: 0.70), AutoEqFilter(kind: .peaking, freq: 65.0, gainDB: 1.3, q: 2.62), AutoEqFilter(kind: .peaking, freq: 319.0, gainDB: 1.1, q: 1.85), AutoEqFilter(kind: .peaking, freq: 590.0, gainDB: -1.5, q: 3.80), AutoEqFilter(kind: .peaking, freq: 5597.0, gainDB: -1.6, q: 5.88)
        ]),
        AutoEqProfile(id: "autoeq.apple.airpods.max", name: "Apple AirPods Max", kind: .overEar, preampDB: -4.7, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -3.0, q: 0.70), AutoEqFilter(kind: .peaking, freq: 7273.0, gainDB: 3.6, q: 2.41), AutoEqFilter(kind: .peaking, freq: 218.0, gainDB: -2.9, q: 1.41), AutoEqFilter(kind: .peaking, freq: 1031.0, gainDB: -3.2, q: 0.99), AutoEqFilter(kind: .peaking, freq: 3185.0, gainDB: 3.1, q: 0.56), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -5.5, q: 0.70), AutoEqFilter(kind: .peaking, freq: 9508.0, gainDB: 2.7, q: 2.20), AutoEqFilter(kind: .peaking, freq: 66.0, gainDB: 0.6, q: 1.65), AutoEqFilter(kind: .peaking, freq: 4045.0, gainDB: 2.1, q: 5.82), AutoEqFilter(kind: .peaking, freq: 4834.0, gainDB: -1.8, q: 6.00)
        ]),
        AutoEqProfile(id: "autoeq.audio.technica.ath.m50x", name: "Audio-Technica ATH-M50x", kind: .overEar, preampDB: -3.1, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 0.6, q: 0.70), AutoEqFilter(kind: .peaking, freq: 156.0, gainDB: -5.2, q: 0.73), AutoEqFilter(kind: .peaking, freq: 326.0, gainDB: 5.3, q: 1.59), AutoEqFilter(kind: .peaking, freq: 7077.0, gainDB: 2.8, q: 2.22), AutoEqFilter(kind: .peaking, freq: 3483.0, gainDB: 2.1, q: 5.82), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -4.1, q: 0.70), AutoEqFilter(kind: .peaking, freq: 45.0, gainDB: -1.1, q: 1.90), AutoEqFilter(kind: .peaking, freq: 66.0, gainDB: 1.4, q: 3.59), AutoEqFilter(kind: .peaking, freq: 787.0, gainDB: -0.5, q: 1.79), AutoEqFilter(kind: .peaking, freq: 1640.0, gainDB: 0.9, q: 3.41)
        ]),
        AutoEqProfile(id: "autoeq.beyerdynamic.dt.770.pro", name: "Beyerdynamic DT 770 Pro", kind: .overEar, preampDB: -5.1, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -3.0, q: 0.70), AutoEqFilter(kind: .peaking, freq: 6430.0, gainDB: -4.2, q: 0.97), AutoEqFilter(kind: .peaking, freq: 3684.0, gainDB: 6.8, q: 2.88), AutoEqFilter(kind: .peaking, freq: 213.0, gainDB: 3.5, q: 2.46), AutoEqFilter(kind: .peaking, freq: 139.0, gainDB: -3.9, q: 4.92), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -5.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 93.0, gainDB: 3.5, q: 3.00), AutoEqFilter(kind: .peaking, freq: 9561.0, gainDB: 2.3, q: 1.86), AutoEqFilter(kind: .peaking, freq: 45.0, gainDB: -1.3, q: 1.74), AutoEqFilter(kind: .peaking, freq: 119.0, gainDB: -2.1, q: 5.83)
        ]),
        AutoEqProfile(id: "autoeq.bose.noise.cancelling.headphones.700", name: "Bose Noise Cancelling Headphones 700", kind: .overEar, preampDB: -7.0, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -2.5, q: 0.70), AutoEqFilter(kind: .peaking, freq: 180.0, gainDB: -3.8, q: 0.99), AutoEqFilter(kind: .peaking, freq: 1236.0, gainDB: 2.7, q: 4.06), AutoEqFilter(kind: .peaking, freq: 27.0, gainDB: 3.7, q: 0.98), AutoEqFilter(kind: .peaking, freq: 8335.0, gainDB: 6.8, q: 1.58), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: 0.3, q: 0.70), AutoEqFilter(kind: .peaking, freq: 4828.0, gainDB: -4.2, q: 5.68), AutoEqFilter(kind: .peaking, freq: 3430.0, gainDB: 1.4, q: 2.66), AutoEqFilter(kind: .peaking, freq: 6625.0, gainDB: 1.8, q: 6.00), AutoEqFilter(kind: .peaking, freq: 816.0, gainDB: -0.7, q: 2.91)
        ]),
        AutoEqProfile(id: "autoeq.bose.quietcomfort.45", name: "Bose QuietComfort 45", kind: .overEar, preampDB: -2.2, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -1.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 161.0, gainDB: -2.2, q: 1.15), AutoEqFilter(kind: .peaking, freq: 5490.0, gainDB: -7.7, q: 2.06), AutoEqFilter(kind: .peaking, freq: 4242.0, gainDB: 3.5, q: 0.24), AutoEqFilter(kind: .peaking, freq: 2328.0, gainDB: -5.2, q: 2.15), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -7.0, q: 0.70), AutoEqFilter(kind: .peaking, freq: 8352.0, gainDB: 2.9, q: 1.93), AutoEqFilter(kind: .peaking, freq: 390.0, gainDB: 0.5, q: 2.32), AutoEqFilter(kind: .peaking, freq: 6508.0, gainDB: -1.0, q: 5.04), AutoEqFilter(kind: .peaking, freq: 70.0, gainDB: -0.1, q: 1.97)
        ]),
        AutoEqProfile(id: "autoeq.hifiman.sundara.post.2020.earpads", name: "HIFIMAN Sundara (post-2020 earpads)", kind: .overEar, preampDB: -6.6, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 8.9, q: 0.70), AutoEqFilter(kind: .peaking, freq: 56.0, gainDB: -4.5, q: 0.40), AutoEqFilter(kind: .peaking, freq: 971.0, gainDB: -1.8, q: 1.62), AutoEqFilter(kind: .peaking, freq: 2115.0, gainDB: 2.1, q: 2.21), AutoEqFilter(kind: .peaking, freq: 8270.0, gainDB: 1.4, q: 0.96), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -3.1, q: 0.70), AutoEqFilter(kind: .peaking, freq: 246.0, gainDB: -0.6, q: 1.21), AutoEqFilter(kind: .peaking, freq: 128.0, gainDB: 0.7, q: 1.44), AutoEqFilter(kind: .peaking, freq: 59.0, gainDB: -0.6, q: 2.26), AutoEqFilter(kind: .peaking, freq: 35.0, gainDB: 0.2, q: 1.56)
        ]),
        AutoEqProfile(id: "autoeq.philips.shp9500", name: "Philips SHP9500", kind: .overEar, preampDB: -6.4, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 6.5, q: 0.70), AutoEqFilter(kind: .peaking, freq: 5734.0, gainDB: -5.7, q: 2.84), AutoEqFilter(kind: .peaking, freq: 110.0, gainDB: -3.0, q: 0.81), AutoEqFilter(kind: .peaking, freq: 2130.0, gainDB: 3.7, q: 2.76), AutoEqFilter(kind: .peaking, freq: 412.0, gainDB: 1.0, q: 1.39), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -2.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 1113.0, gainDB: -0.6, q: 2.07), AutoEqFilter(kind: .peaking, freq: 7370.0, gainDB: 2.1, q: 5.98), AutoEqFilter(kind: .peaking, freq: 4477.0, gainDB: -1.7, q: 6.00), AutoEqFilter(kind: .peaking, freq: 3566.0, gainDB: 1.3, q: 6.00)
        ]),
        AutoEqProfile(id: "autoeq.sennheiser.hd.600", name: "Sennheiser HD 600", kind: .overEar, preampDB: -6.3, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 6.5, q: 0.70), AutoEqFilter(kind: .peaking, freq: 125.0, gainDB: -2.7, q: 0.55), AutoEqFilter(kind: .peaking, freq: 8445.0, gainDB: 3.3, q: 1.61), AutoEqFilter(kind: .peaking, freq: 522.0, gainDB: 0.7, q: 1.02), AutoEqFilter(kind: .peaking, freq: 1298.0, gainDB: -1.2, q: 2.14), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -3.1, q: 0.70), AutoEqFilter(kind: .peaking, freq: 3158.0, gainDB: -1.8, q: 3.67), AutoEqFilter(kind: .peaking, freq: 2166.0, gainDB: 0.9, q: 3.32), AutoEqFilter(kind: .peaking, freq: 6639.0, gainDB: 2.2, q: 5.82), AutoEqFilter(kind: .peaking, freq: 5433.0, gainDB: -1.2, q: 5.70)
        ]),
        AutoEqProfile(id: "autoeq.sennheiser.hd.650", name: "Sennheiser HD 650", kind: .overEar, preampDB: -6.1, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: 6.4, q: 0.70), AutoEqFilter(kind: .peaking, freq: 8800.0, gainDB: 5.1, q: 1.42), AutoEqFilter(kind: .peaking, freq: 118.0, gainDB: -3.1, q: 0.50), AutoEqFilter(kind: .peaking, freq: 37.0, gainDB: 0.7, q: 3.96), AutoEqFilter(kind: .peaking, freq: 3169.0, gainDB: -1.7, q: 3.89), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -2.1, q: 0.70), AutoEqFilter(kind: .peaking, freq: 1227.0, gainDB: -1.2, q: 2.53), AutoEqFilter(kind: .peaking, freq: 2055.0, gainDB: 1.2, q: 3.23), AutoEqFilter(kind: .peaking, freq: 587.0, gainDB: 0.4, q: 1.19), AutoEqFilter(kind: .peaking, freq: 5332.0, gainDB: -1.1, q: 5.75)
        ]),
        AutoEqProfile(id: "autoeq.sony.wh.1000xm4", name: "Sony WH-1000XM4", kind: .overEar, preampDB: -6.1, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -4.2, q: 0.70), AutoEqFilter(kind: .peaking, freq: 143.0, gainDB: -5.2, q: 1.10), AutoEqFilter(kind: .peaking, freq: 2289.0, gainDB: 6.1, q: 1.57), AutoEqFilter(kind: .peaking, freq: 56.0, gainDB: 1.2, q: 1.19), AutoEqFilter(kind: .peaking, freq: 5144.0, gainDB: -3.2, q: 6.00), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: -1.0, q: 0.70), AutoEqFilter(kind: .peaking, freq: 407.0, gainDB: 1.7, q: 3.14), AutoEqFilter(kind: .peaking, freq: 6715.0, gainDB: 3.0, q: 5.99), AutoEqFilter(kind: .peaking, freq: 1007.0, gainDB: 1.0, q: 3.41), AutoEqFilter(kind: .peaking, freq: 576.0, gainDB: -1.2, q: 3.55)
        ]),
        AutoEqProfile(id: "autoeq.sony.wh.1000xm5", name: "Sony WH-1000XM5", kind: .overEar, preampDB: -6.2, filters: [
            AutoEqFilter(kind: .lowShelf, freq: 105.0, gainDB: -3.2, q: 0.70), AutoEqFilter(kind: .peaking, freq: 2448.0, gainDB: 6.9, q: 2.46), AutoEqFilter(kind: .peaking, freq: 173.0, gainDB: -5.6, q: 0.96), AutoEqFilter(kind: .peaking, freq: 3028.0, gainDB: -5.4, q: 2.03), AutoEqFilter(kind: .peaking, freq: 1327.0, gainDB: 3.3, q: 0.58), AutoEqFilter(kind: .highShelf, freq: 10000.0, gainDB: 4.9, q: 0.70), AutoEqFilter(kind: .peaking, freq: 6110.0, gainDB: -2.3, q: 5.81), AutoEqFilter(kind: .peaking, freq: 875.0, gainDB: -1.2, q: 4.07), AutoEqFilter(kind: .peaking, freq: 1197.0, gainDB: 1.0, q: 3.28), AutoEqFilter(kind: .peaking, freq: 63.0, gainDB: 0.4, q: 2.13)
        ]),
    ]

    static func profile(id: String) -> AutoEqProfile? {
        return all.first { $0.id == id }
    }
}
