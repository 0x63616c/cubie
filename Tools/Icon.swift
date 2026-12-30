import AppKit
@main struct Render {
    static func main() throws {
        let w = 1024
        let ctx = CGContext(data:nil, width:w, height:w, bitsPerComponent:8, bytesPerRow:w*4, space:CGColorSpace(name:CGColorSpace.sRGB)!, bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.translateBy(x:0,y:1024)
        ctx.scaleBy(x:1,y:-1)
        ctx.setFillColor(CGColor(red:0.94, green:0.958, blue:1, alpha:1))
        ctx.fill(CGRect(x:0,y:0,width:1024,height:1024))
        CubeRenderer(cube: Cube.solved, yaw:-0.65, pitch:0.56, move:Move(.up), progress:0.20,zoom:0.84).draw(in:ctx,size:CGSize(width:w,height:w))
        let data = NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png, properties:[:])!
        try data.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
    }
}
