package com.aaronksears.courseload.core

import org.junit.Assert.*
import org.junit.Test

class StudyTest {
    private fun topic(id: String, name: String, score: Double, date: String, level: Int = 8) = ClassTopics.Topic(id, name, score = score, lectures = listOf(ClassTopics.Lecture("r$id", date = date)), level = level, first = date)
    private val three = ClassTopics(listOf(topic("a", "Mitosis", 3.0, "2027-01-20"), topic("b", "Enzymes", 9.0, "2027-01-12"), topic("c", "Cells", 5.0, "2027-01-08")), listOf(ClassTopics.Link("a", "c", 2)), listOf(ClassTopics.Node("r1", "First", "2027-01-08", listOf("a", "b", "gone"))))

    @Test fun `topics in each order`() { assertEquals(listOf("b", "c", "a"), three.sorted(ClassTopics.Sort.STRESS).map { it.id }); assertEquals(listOf("c", "b", "a"), three.sorted(ClassTopics.Sort.TAUGHT).map { it.id }); assertEquals(listOf("c", "b", "a"), three.sorted(ClassTopics.Sort.NAME).map { it.id }); assertEquals(listOf("b"), three.sorted(ClassTopics.Sort.NAME, " enz ").map { it.id }) }
    @Test fun `the map joins topics and lectures`() { val g = TopicGraph.of(three, true); assertEquals(4, g.nodes.size); assertEquals(3, g.edges.size); assertEquals(setOf("a", "c", "lec:r1"), g.near("a")); assertEquals(1, TopicGraph.of(three, false).edges.size) }
    @Test fun `the map is the same every time and fits`() { val many = ClassTopics((1..40).map { topic("$it", "Topic number $it", 1.0, "2027-01-08") }, (2..40).map { ClassTopics.Link("${it / 2}", "$it") }); val a = TopicGraph.laid(TopicGraph.of(many, false), "class"); val b = TopicGraph.laid(TopicGraph.of(many, false), "class")
        assertEquals(a.nodes.map { it.x to it.y }, b.nodes.map { it.x to it.y }); val (s, dx, dy) = a.fit(380f, 500f); assertTrue(s > .05f)
        for (n in a.nodes) { assertTrue(n.id, kotlin.math.abs(n.x * s + dx) <= 190.5f); assertTrue(n.id, kotlin.math.abs(n.y * s + dy) <= 250.5f) } }
    @Test fun `a plan starts a week before an exam and three days before a quiz`() {
        val e = Assignment("e", "c", "Midterm", "exam", dueDate = "2027-02-20"); val f = StudyPlan.defaults(e, "2027-02-01"); assertEquals("2027-02-19", f.take); assertEquals("2027-02-12", f.start); assertEquals(5, f.sessions)
        val q = StudyPlan.defaults(e.copy(type = "quiz"), "2027-02-18"); assertEquals("2027-02-18", q.start); assertEquals(2, q.sessions)
        assertEquals(listOf(6), StudyPlan.skip(false)); assertEquals(0, StudyPlan.skip(true).size) }
    @Test fun `missed sessions ask to be spread again`() { val e = Assignment("e", "c", "Midterm", "exam", dueDate = "2027-02-20"); fun s(d: String, done: Boolean = false) = Assignment(d, "c", "s", "study", dueDate = d, status = if (done) "done" else "not_started")
        assertTrue(StudyPlan.needsRespread(e, listOf(s("2027-02-10")), "2027-02-11")); assertFalse(StudyPlan.needsRespread(e, listOf(s("2027-02-10", true), s("2027-02-12")), "2027-02-11")); assertTrue(StudyPlan.needsRespread(e, listOf(s("2027-02-25")), "2027-02-11")) }
    @Test fun `a guide's marks open the lecture there`() { val g = StudyGuide("g", contentMd = "See [L1 12:34], [L2] and [L9 1:02:03].", lectures = mapOf("L1" to StudyGuide.Source("r1", "Cells"), "L2" to StudyGuide.Source("r2", "Atoms")))
        assertEquals("See [Cells, 12:34](https://lecture.courseload.invalid/L1/754), [Atoms](https://lecture.courseload.invalid/L2) and `L9, 1:02:03`.", g.linked); assertEquals("r1" to 754.0, g.spot("https://lecture.courseload.invalid/L1/754")); assertEquals("r2" to null, g.spot("https://lecture.courseload.invalid/L2")); assertNull(g.spot("https://example.com/L1")) }
    @Test fun `a selection grows to whole words`() { val t = "The cell's  wall is rigid."; assertEquals("cell's wall", wholeWords(t, 6, 14)); assertEquals("cell's wall", wholeWords(t, 14, 6)); assertEquals("", wholeWords(t, 5, 5)); assertEquals("rigid", wholeWords(t, 20, 25)) }
}
