import UIKit

/// Icon vẽ bằng code (iOS 12 không có SF Symbols). Trả về ảnh "template" để tô màu bằng tintColor.
enum Icons {
    private static func make(_ size: CGFloat, _ draw: @escaping (CGFloat) -> Void) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let image = renderer.image { _ in
            UIColor.black.setFill()
            UIColor.black.setStroke()
            draw(size)
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    private static func line(_ p: UIBezierPath, _ s: CGFloat, _ width: CGFloat = 0.085) {
        p.lineWidth = s * width
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.stroke()
    }

    private static func triangle(_ s: CGFloat, x0: CGFloat, x1: CGFloat) {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: s * (x0 + 0.04), y: s * 0.19))
        p.addLine(to: CGPoint(x: s * (x1 - 0.05), y: s * 0.5))
        p.addLine(to: CGPoint(x: s * (x0 + 0.04), y: s * 0.81))
        p.close()
        p.fill()
        line(p, s, 0.09)
    }

    private static func backTriangle(_ s: CGFloat, x0: CGFloat, x1: CGFloat) {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: s * (x1 - 0.04), y: s * 0.19))
        p.addLine(to: CGPoint(x: s * (x0 + 0.05), y: s * 0.5))
        p.addLine(to: CGPoint(x: s * (x1 - 0.04), y: s * 0.81))
        p.close()
        p.fill()
        line(p, s, 0.09)
    }

    private static func arrowHead(_ s: CGFloat, at tip: CGPoint, pointingRight: Bool) {
        let d = s * 0.12
        let p = UIBezierPath()
        p.move(to: tip)
        p.addLine(to: CGPoint(x: tip.x + (pointingRight ? -d : d), y: tip.y - d))
        p.addLine(to: CGPoint(x: tip.x + (pointingRight ? -d : d), y: tip.y + d))
        p.close()
        p.fill()
    }

    // MARK: - Phát nhạc

    static func play(_ size: CGFloat) -> UIImage {
        return make(size) { s in Icons.triangle(s, x0: 0.22, x1: 0.9) }
    }

    static func pause(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            UIBezierPath(roundedRect: CGRect(x: s * 0.2, y: s * 0.14, width: s * 0.22, height: s * 0.72), cornerRadius: s * 0.04).fill()
            UIBezierPath(roundedRect: CGRect(x: s * 0.58, y: s * 0.14, width: s * 0.22, height: s * 0.72), cornerRadius: s * 0.04).fill()
        }
    }

    static func next(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            Icons.triangle(s, x0: 0.08, x1: 0.56)
            Icons.triangle(s, x0: 0.44, x1: 0.92)
        }
    }

    static func previous(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            Icons.backTriangle(s, x0: 0.08, x1: 0.56)
            Icons.backTriangle(s, x0: 0.44, x1: 0.92)
        }
    }

    /// Ngẫu nhiên và lặp lại: dựng từ ảnh icon người dùng cung cấp (giữ nguyên hình dạng).
    static func shuffle(_ size: CGFloat) -> UIImage { return png(IconData.shuffle, size) }

    static func repeatAll(_ size: CGFloat) -> UIImage { return png(IconData.repeatAll, size) }

    static func repeatOne(_ size: CGFloat) -> UIImage {
        let base = png(IconData.repeatAll, size)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let image = renderer.image { _ in
            base.withRenderingMode(.alwaysOriginal).draw(in: CGRect(x: 0, y: 0, width: size, height: size))
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size * 0.3, weight: .heavy),
                                                        .foregroundColor: UIColor.white]
            let text = "1" as NSString
            let box = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: size * 0.5 - box.width / 2, y: size * 0.5 - box.height / 2), withAttributes: attrs)
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// Icon dựng từ ảnh PNG người dùng cung cấp (dạng template để đổi màu).
    private static func png(_ base64: String, _ size: CGFloat) -> UIImage {
        guard let data = Data(base64Encoded: base64), let raw = UIImage(data: data), let cg = raw.cgImage else {
            return make(size) { _ in }
        }
        let image = UIImage(cgImage: cg, scale: CGFloat(cg.width) / size, orientation: .up)
        return image.withRenderingMode(.alwaysTemplate)
    }

    static func queue(_ size: CGFloat) -> UIImage { return png(IconData.list, size) }

    static func timer(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let ring = UIBezierPath(ovalIn: CGRect(x: s * 0.12, y: s * 0.12, width: s * 0.76, height: s * 0.76))
            Icons.line(ring, s)
            let hands = UIBezierPath()
            hands.move(to: CGPoint(x: s * 0.5, y: s * 0.28))
            hands.addLine(to: CGPoint(x: s * 0.5, y: s * 0.5))
            hands.addLine(to: CGPoint(x: s * 0.66, y: s * 0.6))
            Icons.line(hands, s)
        }
    }

    // MARK: - Thư viện

    static func heart(_ size: CGFloat, filled: Bool) -> UIImage {
        return make(size) { s in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: s * 0.5, y: s * 0.86))
            p.addCurve(to: CGPoint(x: s * 0.12, y: s * 0.38),
                       controlPoint1: CGPoint(x: s * 0.2, y: s * 0.66), controlPoint2: CGPoint(x: s * 0.1, y: s * 0.52))
            p.addCurve(to: CGPoint(x: s * 0.5, y: s * 0.28),
                       controlPoint1: CGPoint(x: s * 0.14, y: s * 0.2), controlPoint2: CGPoint(x: s * 0.4, y: s * 0.18))
            p.addCurve(to: CGPoint(x: s * 0.88, y: s * 0.38),
                       controlPoint1: CGPoint(x: s * 0.6, y: s * 0.18), controlPoint2: CGPoint(x: s * 0.86, y: s * 0.2))
            p.addCurve(to: CGPoint(x: s * 0.5, y: s * 0.86),
                       controlPoint1: CGPoint(x: s * 0.9, y: s * 0.52), controlPoint2: CGPoint(x: s * 0.8, y: s * 0.66))
            p.close()
            if filled {
                p.fill()
            } else {
                Icons.line(p, s, 0.075)
            }
        }
    }

    static func plus(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: s * 0.5, y: s * 0.18))
            p.addLine(to: CGPoint(x: s * 0.5, y: s * 0.82))
            p.move(to: CGPoint(x: s * 0.18, y: s * 0.5))
            p.addLine(to: CGPoint(x: s * 0.82, y: s * 0.5))
            Icons.line(p, s, 0.1)
        }
    }

    static func more(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            for x in [CGFloat(0.2), 0.5, 0.8] {
                UIBezierPath(ovalIn: CGRect(x: s * x - s * 0.07, y: s * 0.5 - s * 0.07, width: s * 0.14, height: s * 0.14)).fill()
            }
        }
    }

    static func download(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: s * 0.5, y: s * 0.12))
            p.addLine(to: CGPoint(x: s * 0.5, y: s * 0.62))
            p.move(to: CGPoint(x: s * 0.28, y: s * 0.42))
            p.addLine(to: CGPoint(x: s * 0.5, y: s * 0.64))
            p.addLine(to: CGPoint(x: s * 0.72, y: s * 0.42))
            p.move(to: CGPoint(x: s * 0.2, y: s * 0.84))
            p.addLine(to: CGPoint(x: s * 0.8, y: s * 0.84))
            Icons.line(p, s, 0.09)
        }
    }

    /// Khay nhạc có mũi tên đi vào: biểu tượng "Nhạc đã nhập".
    static func imported(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let tray = UIBezierPath()
            tray.move(to: CGPoint(x: s * 0.16, y: s * 0.56))
            tray.addLine(to: CGPoint(x: s * 0.16, y: s * 0.82))
            tray.addLine(to: CGPoint(x: s * 0.84, y: s * 0.82))
            tray.addLine(to: CGPoint(x: s * 0.84, y: s * 0.56))
            Icons.line(tray, s, 0.09)
            let arrow = UIBezierPath()
            arrow.move(to: CGPoint(x: s * 0.5, y: s * 0.12))
            arrow.addLine(to: CGPoint(x: s * 0.5, y: s * 0.58))
            arrow.move(to: CGPoint(x: s * 0.32, y: s * 0.42))
            arrow.addLine(to: CGPoint(x: s * 0.5, y: s * 0.6))
            arrow.addLine(to: CGPoint(x: s * 0.68, y: s * 0.42))
            Icons.line(arrow, s, 0.09)
            // nốt nhạc nhỏ trong khay
            UIBezierPath(ovalIn: CGRect(x: s * 0.36, y: s * 0.64, width: s * 0.12, height: s * 0.1)).fill()
            UIBezierPath(rect: CGRect(x: s * 0.46, y: s * 0.52, width: s * 0.025, height: s * 0.2)).fill()
        }
    }

    static func check(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: s * 0.2, y: s * 0.52))
            p.addLine(to: CGPoint(x: s * 0.42, y: s * 0.74))
            p.addLine(to: CGPoint(x: s * 0.82, y: s * 0.26))
            Icons.line(p, s, 0.11)
        }
    }

    static func close(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: s * 0.24, y: s * 0.24))
            p.addLine(to: CGPoint(x: s * 0.76, y: s * 0.76))
            p.move(to: CGPoint(x: s * 0.76, y: s * 0.24))
            p.addLine(to: CGPoint(x: s * 0.24, y: s * 0.76))
            Icons.line(p, s, 0.1)
        }
    }

    static func chevronDown(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: s * 0.2, y: s * 0.36))
            p.addLine(to: CGPoint(x: s * 0.5, y: s * 0.66))
            p.addLine(to: CGPoint(x: s * 0.8, y: s * 0.36))
            Icons.line(p, s, 0.1)
        }
    }

    // MARK: - Thanh tab

    static func home(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: s * 0.12, y: s * 0.48))
            p.addLine(to: CGPoint(x: s * 0.5, y: s * 0.14))
            p.addLine(to: CGPoint(x: s * 0.88, y: s * 0.48))
            p.move(to: CGPoint(x: s * 0.24, y: s * 0.4))
            p.addLine(to: CGPoint(x: s * 0.24, y: s * 0.84))
            p.addLine(to: CGPoint(x: s * 0.76, y: s * 0.84))
            p.addLine(to: CGPoint(x: s * 0.76, y: s * 0.4))
            Icons.line(p, s, 0.085)
        }
    }

    static func search(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let ring = UIBezierPath(ovalIn: CGRect(x: s * 0.14, y: s * 0.14, width: s * 0.52, height: s * 0.52))
            Icons.line(ring, s, 0.095)
            let handle = UIBezierPath()
            handle.move(to: CGPoint(x: s * 0.62, y: s * 0.62))
            handle.addLine(to: CGPoint(x: s * 0.86, y: s * 0.86))
            Icons.line(handle, s, 0.11)
        }
    }

    static func library(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let box = UIBezierPath(roundedRect: CGRect(x: s * 0.12, y: s * 0.12, width: s * 0.76, height: s * 0.76), cornerRadius: s * 0.16)
            Icons.line(box, s, 0.08)
            UIBezierPath(ovalIn: CGRect(x: s * 0.31, y: s * 0.54, width: s * 0.17, height: s * 0.14)).fill()
            UIBezierPath(rect: CGRect(x: s * 0.44, y: s * 0.3, width: s * 0.045, height: s * 0.33)).fill()
            let flag = UIBezierPath()
            flag.move(to: CGPoint(x: s * 0.44, y: s * 0.3))
            flag.addLine(to: CGPoint(x: s * 0.69, y: s * 0.26))
            flag.addLine(to: CGPoint(x: s * 0.69, y: s * 0.36))
            flag.addLine(to: CGPoint(x: s * 0.44, y: s * 0.4))
            flag.close()
            flag.fill()
        }
    }

    /// Khung chat có dấu trích dẫn: đang chọn = logo gốc đặc; chưa chọn = bản viền rỗng vẽ lại cùng hình dạng.
    static func lyrics(_ size: CGFloat, filled: Bool = false) -> UIImage { return png(filled ? IconData.lyrics : IconData.lyricsOutline, size) }

    /// Biểu tượng "thiết bị này" (laptop) cho nút chọn nơi phát.
    static func device(_ size: CGFloat) -> UIImage { return png(IconData.laptop, size) }

    /// Reverb tối giản: một chấm ở giữa và hai vòng sóng toả ra (vòng ngoài mờ hơn như tiếng vang dần).
    static func reverb(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let c = CGPoint(x: s / 2, y: s / 2)
            UIBezierPath(ovalIn: CGRect(x: c.x - s * 0.08, y: c.y - s * 0.08, width: s * 0.16, height: s * 0.16)).fill()
            let rings: [(CGFloat, CGFloat)] = [(0.25, 1.0), (0.42, 0.5)]
            for (radius, alpha) in rings {
                UIColor.black.withAlphaComponent(alpha).setStroke()
                let ring = UIBezierPath(arcCenter: c, radius: s * radius, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                line(ring, s, 0.075)
            }
        }
    }

    static func sliders(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            let ys: [CGFloat] = [0.24, 0.5, 0.76]
            let xs: [CGFloat] = [0.68, 0.3, 0.55]
            for i in 0..<3 {
                let bar = CGRect(x: s * 0.1, y: s * ys[i] - s * 0.03, width: s * 0.8, height: s * 0.06)
                UIBezierPath(roundedRect: bar, cornerRadius: s * 0.03).fill()
                let knob = CGRect(x: s * xs[i] - s * 0.12, y: s * ys[i] - s * 0.12, width: s * 0.24, height: s * 0.24)
                UIBezierPath(ovalIn: knob).fill()
            }
        }
    }

    static func music(_ size: CGFloat) -> UIImage {
        return make(size) { s in
            UIBezierPath(ovalIn: CGRect(x: s * 0.14, y: s * 0.60, width: s * 0.30, height: s * 0.26)).fill()
            UIBezierPath(rect: CGRect(x: s * 0.40, y: s * 0.16, width: s * 0.07, height: s * 0.60)).fill()
            let flag = UIBezierPath()
            flag.move(to: CGPoint(x: s * 0.40, y: s * 0.16))
            flag.addLine(to: CGPoint(x: s * 0.86, y: s * 0.08))
            flag.addLine(to: CGPoint(x: s * 0.86, y: s * 0.26))
            flag.addLine(to: CGPoint(x: s * 0.40, y: s * 0.36))
            flag.close()
            flag.fill()
        }
    }

    static func clock(_ size: CGFloat) -> UIImage {
        return timer(size)
    }
}
