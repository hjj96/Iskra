#if canImport(MetalKit)
import Foundation
import MetalKit
import QuartzCore
import os
#if canImport(UIKit) && !SWIFT_PACKAGE
import SwiftUI
import UIKit
#endif

/// A stage submits a few contiguous primitive batches per frame. The same
/// pipeline draws the battlefield, hangar, equipment previews and recordings.
private struct SpatialUniforms {
    var lens: SIMD4<Float>
    var screen: SIMD4<Float>
    var grid: SIMD4<Float>
    var levels: SIMD4<Float>
    var lamp: SIMD4<Float>

    init(_ frame: SpatialFrame, _ output: MTLTexture) {
        lens=SIMD4(Float(frame.focus.x),Float(frame.focus.y),
                   2/max(0.01,Float(frame.span.width)),2/max(0.01,Float(frame.span.height)))
        screen=SIMD4(Float(output.width),Float(output.height),SpatialAxes.s,SpatialAxes.c)
        grid=frame.grid
        lamp=frame.floorLight
        levels=SIMD4(frame.glow,frame.exposure,SpatialAxes.ground,frame.transparent ? 1:0)
    }
}

@MainActor
final class IskraMetal {
    static let shared: IskraMetal? = {
        guard let device=MTLCreateSystemDefaultDevice() else { return nil }
        do { return try IskraMetal(device:device) }
        catch {
            Logger(subsystem:"com.verbario.iskra",category:"Metal").fault("Stage unavailable \(String(describing:error),privacy:.public)")
            return nil
        }
    }()

    enum Failure:Error { case noQueue, noLibrary, noFunction(String) }
    let device: MTLDevice
    fileprivate let queue: MTLCommandQueue
    fileprivate let samples: Int
    fileprivate let shadow: MTLRenderPipelineState
    fileprivate let solid: MTLRenderPipelineState
    fileprivate let glass: MTLRenderPipelineState
    fileprivate let light: MTLRenderPipelineState
    fileprivate let rims: MTLRenderPipelineState
    fileprivate let extract: MTLRenderPipelineState
    fileprivate let spread: MTLRenderPipelineState
    fileprivate let finish: MTLRenderPipelineState
    fileprivate let writeDepth: MTLDepthStencilState
    fileprivate let testDepth: MTLDepthStencilState
    fileprivate static let format: MTLPixelFormat = .rgba16Float
    fileprivate static let depth: MTLPixelFormat = .depth32Float
    fileprivate static let output: MTLPixelFormat = .bgra8Unorm

    init(device: MTLDevice, shaders: MTLLibrary? = nil) throws {
        self.device=device
        guard let queue=device.makeCommandQueue() else {throw Failure.noQueue}
        self.queue=queue
        guard let library = shaders ?? device.makeDefaultLibrary() else {throw Failure.noLibrary}
        let count=device.supportsTextureSampleCount(4) ? 4:(device.supportsTextureSampleCount(2) ? 2:1)
        samples=count

        func pipeline(_ vertex:String,_ fragment:String,world:Bool=false,
                      blend:Bool=false,add:Bool=false,display:Bool=false,mask:Bool=false) throws -> MTLRenderPipelineState {
            guard let vs=library.makeFunction(name:vertex) else {throw Failure.noFunction(vertex)}
            guard let fs=library.makeFunction(name:fragment) else {throw Failure.noFunction(fragment)}
            let d=MTLRenderPipelineDescriptor()
            d.label=vertex+" / "+fragment
            d.vertexFunction=vs
            d.fragmentFunction=fs
            d.rasterSampleCount=world ? count:1
            if world { d.depthAttachmentPixelFormat=IskraMetal.depth }
            let target=d.colorAttachments[0]!
            target.pixelFormat = mask ? .r8Unorm : display ? IskraMetal.output : IskraMetal.format
            target.isBlendingEnabled = blend || mask
            if mask {
                target.rgbBlendOperation = .max
                target.sourceRGBBlendFactor = .one
                target.destinationRGBBlendFactor = .one
            } else if blend {
                target.sourceRGBBlendFactor = .one
                target.destinationRGBBlendFactor = add ? .one:.oneMinusSourceAlpha
                target.sourceAlphaBlendFactor = add ? .zero:.one
                target.destinationAlphaBlendFactor = add ? .one:.oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor:d)
        }
        shadow=try pipeline("iskraCaster","iskraShadow",mask:true)
        solid=try pipeline("iskraFace","iskraSurface",world:true)
        glass=try pipeline("iskraFace","iskraSurface",world:true,blend:true)
        rims=try pipeline("iskraRim","iskraSurface",world:true,blend:true)
        light=try pipeline("iskraFace","iskraSurface",world:true,blend:true,add:true)
        extract=try pipeline("iskraFull","iskraExtract")
        spread=try pipeline("iskraFull","iskraSpread")
        finish=try pipeline("iskraFull","iskraFinish",display:true)
        let state=MTLDepthStencilDescriptor()
        state.depthCompareFunction = .lessEqual
        state.isDepthWriteEnabled=true
        guard let write=device.makeDepthStencilState(descriptor:state) else { throw Failure.noQueue }
        state.isDepthWriteEnabled=false
        guard let test=device.makeDepthStencilState(descriptor:state) else { throw Failure.noQueue }
        writeDepth=write
        testDepth=test
        precondition(MemoryLayout<SpatialVertex>.stride == 32 && MemoryLayout<SpatialEdge>.stride == 48)
        precondition(MemoryLayout<SpatialUniforms>.stride == 64)
    }
}

/// One renderer per surface, one shared device and command queue. Offscreen
/// output is reused when geometry changes but the portrait size stays fixed.
@MainActor
final class MetalStage {
    private final class Targets {
        let color, bloom, intermediate, depth: MTLTexture
        let multisample: MTLTexture?
        let shadow: MTLTexture?

        @MainActor init?(_ gpu:IskraMetal, width:Int,height:Int, floor:Bool) {
            func texture(_ format:MTLPixelFormat, _ w:Int,_ h:Int, transient:Bool=false) -> MTLTexture? {
                let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:w,height:h,mipmapped:false)
                if transient && gpu.samples>1 {
                    d.textureType = .type2DMultisample
                    d.sampleCount=gpu.samples
                }
                d.storageMode = .private
                #if !targetEnvironment(simulator) && !os(macOS)
                if transient {d.storageMode = .memoryless}
                #endif
                d.usage=transient ? [.renderTarget]:[.renderTarget,.shaderRead]
                return gpu.device.makeTexture(descriptor:d)
            }
            let w=max(1,(width+3)/4),h=max(1,(height+3)/4)
            guard let c=texture(IskraMetal.format,width,height),let b=texture(IskraMetal.format,w,h),
                  let mid=texture(IskraMetal.format,w,h),let z=texture(IskraMetal.depth,width,height,transient:true)
            else {return nil}
            if floor {
                guard let map = texture(.r8Unorm, (width + 1) / 2, (height + 1) / 2) else { return nil }
                shadow = map
            } else { shadow = nil }
            color=c
            bloom=b
            intermediate=mid
            depth=z
            if gpu.samples>1 {
                guard let ms=texture(IskraMetal.format,width,height,transient:true) else {return nil}
                multisample=ms
            } else {multisample=nil}
        }
    }

    private struct Ranges {
        let glass, light, edges, length: Int

        init(_ mesh: SpatialMesh) {
            let face=MemoryLayout<SpatialVertex>.stride
            func pad(_ x: Int) -> Int { (x+255) & ~255 }
            glass=pad(mesh.solids.count*face)
            light=glass+pad(mesh.glass.count*face)
            edges=light+pad(mesh.light.count*face)
            length=edges+pad(mesh.edges.count*MemoryLayout<SpatialEdge>.stride)
        }

        func write(_ mesh:SpatialMesh, to buffer:MTLBuffer) {
            let destination=buffer.contents()
            func store<T>(_ values:[T],_ offset:Int) {
                guard !values.isEmpty else {return}
                values.withUnsafeBytes { bytes in
                    if let src=bytes.baseAddress {
                        destination.advanced(by:offset).copyMemory(from:src,byteCount:bytes.count)
                    }
                }
            }
            store(mesh.solids,0)
            store(mesh.glass,glass)
            store(mesh.light,light)
            store(mesh.edges,edges)
        }
    }

    private let gpu:IskraMetal
    private var current:Targets?
    private var surfaces=[MTLBuffer?](repeating:nil,count:3)
    private let available=DispatchSemaphore(value:3)
    private var next=0
    private var readback:MTLTexture?

    init(_ gpu:IskraMetal) {self.gpu=gpu}

    func releaseMemory() {
        current=nil
        readback=nil
        surfaces=[nil,nil,nil]
    }

    @discardableResult
    func draw(_ frame:SpatialFrame, to output:MTLTexture, drawable:CAMetalDrawable?=nil,
              scene: BattleScene? = nil) -> Bool {
        let wait=drawable == nil
        guard output.width>0,output.height>0,output.pixelFormat == IskraMetal.output,
              available.wait(timeout:wait ? .distantFuture:.now()) == .success else {return false}
        var committed=false
        defer { if !committed { available.signal() } }
        if current?.color.width != output.width || current?.color.height != output.height
            || (current?.shadow != nil) != frame.hasFloor {
            current=Targets(gpu,width:output.width,height:output.height,floor:frame.hasFloor)
        }
        let m=frame.mesh
        let range=Ranges(m)
        guard let target=current,let work=gpu.queue.makeCommandBuffer() else {return false}
        if (surfaces[next]?.length ?? -1)<range.length {
            let length=max(65536,(range.length+65535) & ~65535)
            guard length<=gpu.device.maxBufferLength else {return false}
            surfaces[next]=gpu.device.makeBuffer(length:length,options:.storageModeShared)
        }
        guard let buffer=surfaces[next] else {return false}
        range.write(m,to:buffer)
        var uniforms=SpatialUniforms(frame,output)
        let bytes = MemoryLayout<SpatialUniforms>.stride
        if let shadow = target.shadow {
            // Same vertex upload as the main pass. The six corners of the
            // arena floor are not casters. Skip this pass for equipment cards.
            let descriptor = MTLRenderPassDescriptor()
            let mask = descriptor.colorAttachments[0]!
            mask.texture = shadow
            mask.loadAction = .clear
            mask.clearColor = MTLClearColorMake(0, 0, 0, 0)
            mask.storeAction = .store
            guard let caster = work.makeRenderCommandEncoder(descriptor: descriptor) else { return false }
            caster.label = "Projected chassis and machinery"
            if m.solids.count > 6 {
                caster.setRenderPipelineState(gpu.shadow)
                caster.setVertexBuffer(buffer, offset: 0, index: 0)
                caster.setVertexBytes(&uniforms, length: bytes, index: 1)
                caster.drawPrimitives(type: .triangle, vertexStart: 6, vertexCount: m.solids.count - 6, instanceCount: 1)
            }
            caster.endEncoding()
        }
        let pass=MTLRenderPassDescriptor()
        let main=pass.colorAttachments[0]!
        main.texture=target.multisample ?? target.color
        main.resolveTexture=target.multisample == nil ? nil:target.color
        main.loadAction = .clear
        let sky=frame.background
        main.clearColor=frame.transparent ? MTLClearColorMake(0,0,0,0)
            : MTLClearColorMake(Double(sky.x),Double(sky.y),Double(sky.z),1)
        main.storeAction=target.multisample == nil ? .store:.multisampleResolve
        pass.depthAttachment.texture=target.depth
        pass.depthAttachment.clearDepth=1
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        guard let e=work.makeRenderCommandEncoder(descriptor:pass) else {return false}
        e.label="Armour, floor, glass, illuminated edges"
        e.setCullMode(.none)
        // Bind a valid resource on portraits as well. Without a floor the
        // shader never enters the branch that would sample it.
        e.setFragmentTexture(target.shadow ?? target.bloom, index: 0)
        e.setVertexBytes(&uniforms,length:bytes,index:1)
        e.setFragmentBytes(&uniforms,length:bytes,index:1)
        func batch(_ state:MTLRenderPipelineState,_ offset:Int,_ count:Int,_ instances:Int=1) {
            guard count>0,instances>0 else {return}
            e.setRenderPipelineState(state)
            e.setVertexBuffer(buffer,offset:offset,index:0)
            e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:count,instanceCount:instances)
        }
        e.setDepthStencilState(gpu.writeDepth)
        batch(gpu.solid,0,m.solids.count)
        e.setDepthStencilState(gpu.testDepth)
        batch(gpu.glass,range.glass,m.glass.count)
        batch(gpu.rims,range.edges,6,m.edges.count)
        batch(gpu.light,range.light,m.light.count)
        e.endEncoding()

        func full(_ pipeline:MTLRenderPipelineState,_ source:MTLTexture,_ destination:MTLTexture,
                  offset:SIMD2<Float>?=nil,emission:MTLTexture?=nil) -> Bool {
            let pass=MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture=destination
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
            guard let e=work.makeRenderCommandEncoder(descriptor:pass) else {return false}
            e.setRenderPipelineState(pipeline)
            e.setFragmentTexture(source,index:0)
            if let emission {
                e.setFragmentTexture(emission,index:1)
                e.setFragmentBytes(&uniforms,length:bytes,index:1)
            }
            if var offset {e.setFragmentBytes(&offset,length:MemoryLayout<SIMD2<Float>>.stride,index:0)}
            e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
            e.endEncoding()
            return true
        }
        let w=Float(target.bloom.width),h=Float(target.bloom.height)
        if frame.glow>0 {
            guard full(gpu.extract,target.color,target.bloom),
                  full(gpu.spread,target.bloom,target.intermediate,offset:SIMD2(1/w,0)),
                  full(gpu.spread,target.intermediate,target.bloom,offset:SIMD2(0,1/h)) else {return false}
        }
        guard full(gpu.finish,target.color,output,emission:frame.glow>0 ? target.bloom:target.color) else {return false}
        if let drawable {
            if let scene, let ticket = scene.displayTicket() {
                drawable.addPresentedHandler { [weak scene] receipt in
                    let time = receipt.presentedTime
                    Task { @MainActor [weak scene] in scene?.didPresent(ticket, at: time) }
                }
            }
            work.present(drawable)
        }
        let token=available
        work.addCompletedHandler { command in
            token.signal()
            if let error=command.error {
                Logger(subsystem:"com.verbario.iskra",category:"Metal").error("Submission failed \(String(describing:error),privacy:.public)")
            }
        }
        next=(next+1)%surfaces.count
        committed=true
        work.commit()
        // Only a requested still or export reads back. Live frames never
        // synchronise the CPU with the GPU or allocate an image.
        if wait {
            work.waitUntilCompleted()
            return work.status == .completed
        }
        return true
    }

    #if canImport(UIKit) && !SWIFT_PACKAGE
    func portrait(_ frame:SpatialFrame,size:CGSize,scale:CGFloat=1) -> UIImage? {
        guard size.width.isFinite,size.height.isFinite,scale.isFinite,scale>0,
              size.width>0,size.height>0 else {return nil}
        let w=Int(min(4096,ceil(size.width*scale))),h=Int(min(4096,ceil(size.height*scale)))
        if readback?.width != w || readback?.height != h {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:IskraMetal.output,width:w,height:h,mipmapped:false)
            d.usage = .renderTarget
            d.storageMode = .shared
            readback=gpu.device.makeTexture(descriptor:d)
        }
        guard let tex=readback,draw(frame,to:tex) else {return nil}
        let row=w*4
        var rgba=Data(count:row*h)
        rgba.withUnsafeMutableBytes { pixels in
            if let address=pixels.baseAddress {
                tex.getBytes(address,bytesPerRow:row,from:MTLRegionMake2D(0,0,w,h),mipmapLevel:0)
            }
        }
        let alpha=CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue)
        guard let provider=CGDataProvider(data:rgba as CFData),
              let image=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:row,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:[.byteOrder32Little,alpha],
                                provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
        else {return nil}
        return UIImage(cgImage:image,scale:scale,orientation:.up)
    }
    #endif
}

#if canImport(UIKit) && !SWIFT_PACKAGE
/// A single drawable owns the complete 3D world. Only input affordances and
/// accessible SwiftUI text live in the display's coordinate system.
@MainActor
final class StageViewport: MTKView {
    private let renderer:MetalStage?
    private var scene:BattleScene?
    private var opening:Task<Void,Never>?
    private var ready=false
    private var lastSubmission: UInt64?
    private weak var stickTouch:UITouch?
    private let base=CAShapeLayer()
    private let thumb=CAShapeLayer()
    var still: SpatialFrame?
    private var preview: SpatialModel?
    private var reveal = false
    private var revealStart: TimeInterval?
    private var previewSize: CGSize = .zero

    init(battle:BattleScene?=nil) {
        let gpu=IskraMetal.shared
        renderer=gpu.map {MetalStage($0)}
        super.init(frame:.zero,device:gpu?.device)
        colorPixelFormat=IskraMetal.output
        depthStencilPixelFormat = .invalid
        framebufferOnly=true
        preferredFramesPerSecond=60
        autoResizeDrawable=true
        isOpaque=battle != nil
        layer.isOpaque=isOpaque
        backgroundColor=isOpaque ? UIColor(red:0.014,green:0.041,blue:0.09,alpha:1):.clear
        isMultipleTouchEnabled=true
        isUserInteractionEnabled=battle != nil
        isPaused=true
        enableSetNeedsDisplay=battle==nil
        if let battle {
            setUpStick()
            present(battle)
        }
        if gpu == nil && battle != nil {
            let message=UILabel()
            message.text=String(localized:"Для игры требуется Metal. Перезапустите приложение или обновите iOS.")
            message.numberOfLines=0
            message.font=UIFont.preferredFont(forTextStyle:.body)
            message.textAlignment = .center
            message.textColor = .white
            message.translatesAutoresizingMaskIntoConstraints=false
            addSubview(message)
            NSLayoutConstraint.activate([
                message.leadingAnchor.constraint(equalTo:leadingAnchor,constant:20),
                message.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-20),
                message.centerYAnchor.constraint(equalTo:centerYAnchor)
            ])
        }
    }

    required init(coder:NSCoder) {fatalError("Use init(battle:)")}

    func present(_ next:BattleScene) {
        guard scene !== next,renderer != nil else { return }
        if scene != nil { close() }
        scene=next
        opening=Task { @MainActor [weak self] in
            await next.prepareForDisplay()
            guard !Task.isCancelled,let self,self.scene === next else {return}
            next.attach(size:self.bounds.size)
            self.ready=true
            self.opening=nil
            self.isPaused=self.window == nil
        }
    }

    func display(_ model: SpatialModel, animated: Bool) {
        guard renderer != nil, preview !== model || reveal != animated else { return }
        preview = model
        reveal = animated
        revealStart = nil
        previewSize = .zero
        if still == nil { still = SpatialFrame() }
        schedulePreview()
    }

    private func schedulePreview() {
        guard window != nil, preview != nil else { return }
        let active = revealStart.map { CACurrentMediaTime() - $0 < SpatialReveal.duration } ?? true
        let moves = reveal && !UIAccessibility.isReduceMotionEnabled && active
        isPaused = !moves
        enableSetNeedsDisplay = !moves
        if !moves { setNeedsDisplay() }
    }

    private func setUpStick() {
        for (layer,r) in [(base,CGFloat(49)),(thumb,CGFloat(16))] {
            layer.path=CGPath(ellipseIn:CGRect(x:-r,y:-r,width:r*2,height:r*2),transform:nil)
            layer.fillColor=UIColor(red:0.33,green:0.88,blue:1,alpha:layer === thumb ? 0.51:0.072).cgColor
            layer.strokeColor=UIColor(red:0.73,green:0.95,blue:1,alpha:0.54).cgColor
            layer.lineWidth=1.22
            layer.isHidden=true
            self.layer.addSublayer(layer)
        }
    }

    private func showStick() {
        let point=scene?.joystick
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.isHidden=point==nil
        thumb.isHidden=point==nil
        if let point {
            base.position=CGPoint(x:bounds.midX+point.base.x,y:bounds.midY-point.base.y)
            thumb.position=CGPoint(x:bounds.midX+point.thumb.x,y:bounds.midY-point.thumb.y)
        }
        CATransaction.commit()
    }

    private func position(_ t:UITouch) -> CGPoint {
        let p=t.location(in:self)
        return CGPoint(x:p.x-bounds.midX,y:bounds.midY-p.y)
    }

    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard ready,let scene,stickTouch==nil else {return}
        for touch in touches where scene.touchBegan(position(touch)) {
            stickTouch=touch
            showStick()
            break
        }
    }

    override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard let t=stickTouch,touches.contains(t) else {return}
        scene?.touchMoved(position(t))
        showStick()
    }

    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard let t=stickTouch,touches.contains(t) else {return}
        loseTouch()
    }

    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) {
        touchesEnded(touches,with:event)
    }

    private func loseTouch() {
        stickTouch=nil
        scene?.releaseJoystick()
        showStick()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        lastSubmission=nil
        if window == nil {
            isPaused=true
            loseTouch()
            renderer?.releaseMemory()
        } else if scene != nil {
            isPaused = !ready
        } else if preview != nil {
            schedulePreview()
        } else {
            setNeedsDisplay()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width>0,bounds.height>0 else {return}
        lastSubmission=nil
        if ready, let scene,scene.size != bounds.size {
            loseTouch()
            scene.resize(bounds.size)
        }
        if scene == nil && isPaused { setNeedsDisplay() }
    }

    func close() {
        isPaused=true
        opening?.cancel()
        opening=nil
        loseTouch()
        if ready { scene?.detach() }
        ready=false
        lastSubmission=nil
        scene=nil
        still=nil
        preview=nil
        revealStart=nil
        renderer?.releaseMemory()
    }

    override func draw(_ rect:CGRect) {
        guard let renderer,window != nil,bounds.width>0,bounds.height>0 else {return}
        let frame:SpatialFrame
        var parked = false
        if let scene {
            guard ready else {return}
            scene.update(CACurrentMediaTime())
            if stickTouch != nil || !base.isHidden { showStick() }
            frame=scene.frame
            // Pauses and selection sheets leave the last presented scene
            // in place. Avoid re-uploading and blurring the same geometry.
            if frame.revision == lastSubmission {return}
        } else if let still {
            if let preview {
                let t: Float
                if reveal && !UIAccessibility.isReduceMotionEnabled {
                    let now = CACurrentMediaTime()
                    let start = revealStart ?? now
                    revealStart = start
                    t = min(1, max(0, Float((now - start) / SpatialReveal.duration)))
                } else {
                    t = 1
                }
                parked = t >= 1
                if !parked || !isPaused || previewSize != bounds.size {
                    preview.pose(in: still, size: bounds.size, progress: t)
                    previewSize = bounds.size
                }
            }
            frame=still
        } else {return}
        guard let drawable=currentDrawable else {
            if isPaused { setNeedsDisplay() }
            return
        }
        if renderer.draw(frame,to:drawable.texture,drawable:drawable,scene:scene) {
            lastSubmission=frame.revision
            if parked {
                // A HUD change or rotation requests a fresh depth pass.
                // Keep no idle display link, MSAA targets or upload buffers.
                isPaused = true
                enableSetNeedsDisplay = true
                renderer.releaseMemory()
            }
        } else if scene == nil {
            setNeedsDisplay()
        }
    }
}

@MainActor
struct MetalBattleView:UIViewRepresentable {
    let scene:BattleScene
    func makeUIView(context:Context) -> StageViewport {StageViewport(battle:scene)}
    func updateUIView(_ uiView:StageViewport,context:Context) { uiView.present(scene) }
    static func dismantleUIView(_ uiView:StageViewport,coordinator:()) {uiView.close()}
}

@MainActor
struct MetalPortraitView:UIViewRepresentable {
    let frame:SpatialFrame
    var revision:UInt64=0
    func makeUIView(context:Context) -> StageViewport {StageViewport()}
    func updateUIView(_ uiView:StageViewport,context:Context) {
        uiView.still=frame
        uiView.setNeedsDisplay()
    }
    static func dismantleUIView(_ uiView:StageViewport,coordinator:()) {uiView.close()}
}
#endif
#endif
