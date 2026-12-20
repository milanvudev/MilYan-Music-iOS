import UIKit

/// Bảng màu nền kiểu "Wave", tự thích nghi theo bìa bài hát.
/// Công thức giữ đúng tỉ lệ sáng/đậm của bảng mận hồng trong thiết kế Figma:
/// chỉ đổi sắc độ (hue) và độ bão hoà theo màu gốc, còn độ sáng của từng điểm dừng giữ nguyên.
struct WavePalette {
    let key: String            // dùng để so sánh: cùng key thì không cần chuyển màu lại
    let base: [UIColor]        // 5 màu nền ngang, trái (tối) → phải (sáng)
    let glow: UIColor          // vầng sáng bên phải
    let shadowText: UIColor    // chữ bóng khổng lồ phía sau
    let text: UIColor          // câu hát chính
    let ringLeft: UIColor      // gợn sóng mép trái
    let ringRight: UIColor     // gợn sóng mép phải (sáng hơn vì nền bên phải sáng)

    /// Mận hồng mặc định (khi chưa có bìa hoặc bìa không lấy được màu).
    static let plum = WavePalette(seed: UIColor(red: 0.77, green: 0.26, blue: 0.56, alpha: 1))

    init(seed: UIColor) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        seed.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Đủ đậm để nền không bị xám; bìa gần như đen trắng thì giữ nguyên độ xám.
        let sat: CGFloat = s < 0.12 ? s : min(max(s, 0.4), 0.8)
        let hue = h
        func c(_ satFactor: CGFloat, _ brightness: CGFloat, _ alpha: CGFloat = 1) -> UIColor {
            return UIColor(hue: hue, saturation: min(1, sat * satFactor), brightness: brightness, alpha: alpha)
        }
        key = String(format: "%.3f-%.3f", Double(h), Double(sat))
        base = [c(0.9, 0.14), c(1.0, 0.29), c(1.0, 0.49), c(0.95, 0.77), c(0.82, 0.88)]
        glow = c(0.55, 1.0)
        shadowText = c(1.0, 0.16)
        text = c(0.2, 1.0)
        ringLeft = c(0.35, 1.0, 0.2)
        ringRight = c(0.06, 1.0, 0.62)
    }
}

extension UIImage {
    /// Màu chủ đạo của ảnh bìa: thu nhỏ còn 32x32, điểm ảnh càng sặc sỡ và vừa sáng thì trọng số càng cao.
    /// Gọi ở luồng nền được. Trả nil nếu không đọc được ảnh.
    func waveSeedColor() -> UIColor? {
        guard let cg = cgImage else { return nil }
        let w = 32, h = 32
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }

        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        var i = 0
        while i < px.count {
            let rr = Double(px[i]) / 255, gg = Double(px[i + 1]) / 255, bb = Double(px[i + 2]) / 255
            let mx = max(rr, max(gg, bb)), mn = min(rr, min(gg, bb))
            let sat = mx == 0 ? 0 : (mx - mn) / mx
            let weight = 0.02 + sat * sat * max(0.05, 1 - abs(mx - 0.6))
            r += rr * weight; g += gg * weight; b += bb * weight; total += weight
            i += 4
        }
        guard total > 0 else { return nil }
        return UIColor(red: CGFloat(r / total), green: CGFloat(g / total), blue: CGFloat(b / total), alpha: 1)
    }
}
