import Foundation

var failed = 0
func check(_ what: String, _ ok: Bool, _ got: Any = "") { print(ok ? "ok   " : "FAIL ", what, ok ? "" : got); if !ok { failed += 1 } }

/// Ten topics: a ring of eight with a hub, and one that connects to nothing.
let names = (0..<10).map { "t\($0)" }
var g = TopicGraph(nodes: names.enumerated().map { TopicGraph.Node(id: $1, kind: .topic, label: $1, level: $0 * 10, r: 10) }, edges: (1..<9).map { TopicGraph.Edge(source: "t0", target: "t\($0)", lecture: false, weight: 1) } + [TopicGraph.Edge(source: "t1", target: "t2", lecture: false, weight: 3)])
g = TopicGraph.layout(g, seed: "a class")
func at(_ s: MapSim, _ id: String) -> CGPoint { let b = s.bodies[s.index(id)!]; return CGPoint(x: b.x, y: b.y) }
func far(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
func settle(_ s: inout MapSim) -> Int { var n = 0; while s.moving, n < 6000 { s.step(); n += 1 }; return n }

var sim = MapSim(); sim.load(g)
let steps = settle(&sim)
check("the map opens and comes to rest within ten seconds", steps > 60 && steps < 1200, steps)
let off = names.map { n in far(at(sim, n), CGPoint(x: g.nodes.first { $0.id == n }!.x, y: g.nodes.first { $0.id == n }!.y)) }.max()!
check("it rests close to where it was laid out", off < 45, off)
check("no two topics end up on top of each other", names.allSatisfy { a in names.allSatisfy { a == $0 || far(at(sim, a), at(sim, $0)) > 25 } })

let hub = at(sim, "t0"), leaf = at(sim, "t5"), lone = at(sim, "t9"), away: CGFloat = lone.x > hub.x ? -1 : 1, goal = CGPoint(x: hub.x + 300 * away, y: hub.y + 60)
sim.grab(sim.index("t0")!, at: hub); sim.drag(to: goal)
for _ in 0..<240 { sim.step() }
check("a dragged topic follows the pointer", far(at(sim, "t0"), goal) < 1, at(sim, "t0"))
check("the topics linked to it come along", (at(sim, "t5").x - leaf.x) * away > 60, at(sim, "t5").x - leaf.x)
check("one with no links is hardly moved", abs(at(sim, "t9").x - lone.x) < 130, at(sim, "t9").x - lone.x)
check("it keeps moving while held", sim.moving)
sim.release(CGVector(dx: 600 * away, dy: 0)); sim.step()
check("a thrown topic carries on", (at(sim, "t0").x - goal.x) * away > 1, at(sim, "t0").x - goal.x)
check("letting go lets it settle again", settle(&sim) < 1500 && sim.held == nil)
check("and it drifts back toward the middle", (goal.x - at(sim, "t0").x) * away > 60, at(sim, "t0").x)

let was = at(sim, "t3")
var more = g; more.nodes.append(.init(id: "new", kind: .topic, label: "new", r: 10, x: 40, y: 40)); sim.load(more)
check("a new topic doesn't move the ones already there", at(sim, "t3") == was)
var one = MapSim(); one.load(TopicGraph(nodes: [g.nodes[0]], edges: [])); check("a map of one topic is fine", settle(&one) < 2000)
var same = MapSim(); same.load(TopicGraph(nodes: [0, 1].map { .init(id: "\($0)", kind: .topic, label: "", r: 5) }, edges: [])); _ = settle(&same)
check("topics that start in the same spot separate", far(at(same, "0"), at(same, "1")) > 20)
var none = MapSim(); none.load(TopicGraph(nodes: [], edges: [])); none.step(); check("an empty map is fine", none.bodies.isEmpty)
var quiet = MapSim(); quiet.load(g, still: true); check("with Reduce Motion it opens at rest", !quiet.moving)
exit(failed == 0 ? 0 : 1)
