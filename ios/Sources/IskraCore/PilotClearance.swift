import Foundation

/// A projected, unexpanded hull shared by the combat layers. Use the actual
/// rig for the torso and head, excluding the moving muzzles. This rectangle
/// never participates in movement or damage calculations.
public struct PilotClearance: Equatable, Sendable {
    public let chest: CGPoint
    public let body: CGRect

    public init(ground: CGPoint, radius: CGFloat, sockets: [String:CGPoint]) {
        let r = max(6, min(48,radius))
        let fallback = CGPoint(x:ground.x,y:ground.y+1.3*r)
        chest = sockets["reactor"] ?? sockets["core"] ?? sockets["waist"] ?? fallback
        let neck = sockets["neck"] ?? CGPoint(x:chest.x,y:chest.y+0.9*r)
        let waist = sockets["pelvis"] ?? CGPoint(x:chest.x,y:chest.y-r)
        let head = sockets["helmetBrow"] ?? sockets["head"] ?? CGPoint(x:neck.x,y:neck.y+0.58*r)
        let width = max(r*0.84, 11)
        var rect = CGRect(x:min(chest.x,head.x,waist.x)-width,
                          y:min(ground.y,waist.y)-4,
                          width:2*width+max(chest.x,head.x,waist.x)-min(chest.x,head.x,waist.x),
                          height:max(neck.y,head.y,chest.y)+width-min(ground.y,waist.y)+4)
        for key in ["armSeatR","armSeatL","socket_shR","socket_shL"] {
            guard let p = sockets[key] else { continue }
            let pad = max(5,0.44*r)
            rect = rect.union(CGRect(x:p.x-pad,y:p.y-pad,width:2*pad,height:2*pad))
        }
        body = rect
    }

    /// The casing and trail can sit on opposite sides of the hull.
    /// Keep a ribbon under the pilot until the last trailing sample clears.
    public func crosses(from start: CGPoint, to end: CGPoint, pad: CGFloat) -> Bool {
        let loX = body.minX-pad, hiX = body.maxX+pad
        let loY = body.minY-pad, hiY = body.maxY+pad
        if max(start.x,end.x)<loX || min(start.x,end.x)>hiX ||
           max(start.y,end.y)<loY || min(start.y,end.y)>hiY { return false }
        let dx = end.x-start.x, dy = end.y-start.y
        if abs(dx)<0.001 || abs(dy)<0.001 { return true }
        let x0=(loX-start.x)/dx, x1=(hiX-start.x)/dx
        let y0=(loY-start.y)/dy, y1=(hiY-start.y)/dy
        return max(0,min(x0,x1),min(y0,y1)) <= min(1,max(x0,x1),max(y0,y1))
    }

    public func overlaps(_ p: CGPoint, pad: CGFloat) -> Bool {
        p.x >= body.minX-pad && p.x <= body.maxX+pad && p.y >= body.minY-pad && p.y <= body.maxY+pad
    }
}
