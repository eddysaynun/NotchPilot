import AppKit
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let edge = size * scale
        let image = NSImage(size: NSSize(width: edge, height: edge))
        image.lockFocus()
        let factor = CGFloat(edge) / 1024
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x: factor, y: factor)
        let square = NSBezierPath(roundedRect: NSRect(x: 92,y: 92,width: 840,height: 840), xRadius: 195,yRadius: 195)
        let top = NSColor(srgbRed: 0.245, green: 0.245, blue: 0.245, alpha: 1)
        NSGradient(starting: top, ending: NSColor(srgbRed: 0.025, green: 0.025, blue: 0.025, alpha: 1))!.draw(in: square,angle: -78)
        NSColor.white.withAlphaComponent(0.19).setStroke()
        square.lineWidth = 7
        square.stroke()
        context.translateBy(x: 192, y: 832)
        context.scaleBy(x: 20, y: -20)
        context.setLineWidth(2.8)
        context.setLineCap(.round)
        context.setStrokeColor(NSColor(srgbRed: 0.97,green: 0.97,blue: 0.97,alpha: 1).cgColor)
        context.addArc(center: CGPoint(x:16, y:16),radius:13.6,startAngle: -.pi / 15,endAngle: .pi * 282/180,clockwise:false)
        context.strokePath()
        context.setFillColor(NSColor.white.cgColor)
        context.addLines(between: [CGPoint(x: 20.8,y: 10.8), CGPoint(x: 17.7,y: 24.6),
                                   CGPoint(x: 14.6,y: 18.1), CGPoint(x: 7.7,y: 15.2)])
        context.closePath()
        context.fillPath()
        context.setFillColor(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1).cgColor)
        context.fillEllipse(in: CGRect(x: 22, y: 2.6, width: 7.2, height: 7.2))
        image.unlockFocus()
        let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png,properties: [:])!
        try png.write(to: dir.appendingPathComponent("icon_\(size)x\(size)\(scale==2 ? "@2x" : "").png"))
    }
}
