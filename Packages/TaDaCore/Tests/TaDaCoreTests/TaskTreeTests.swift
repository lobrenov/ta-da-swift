import Testing
@testable import TaDaCore

private let index = VaultIndex([
    makeItem("tasks/Loose later.md", "type: task\nstatus: Not Started\ndueDate: 2026-11-02"),
    makeItem("tasks/Loose soon.md", "type: task\nstatus: Doing\ndueDate: 2026-10-20\ntags: [home]"),
    makeItem("tasks/Loose done.md", "type: task\nstatus: Done"),
    makeItem("projects/Side project.md", "type: project\nstatus: Doing"),
    makeItem("projects/Shipped.md", "type: project\nstatus: Done"),
    makeItem("tasks/Side task.md", "type: task\nstatus: Not Started\nproject: \"[[Side project]]\""),
    makeItem("areas/Work.md", "type: area"),
    makeItem("areas/Home.md", "type: area"),
    makeItem("projects/Garden.md", "type: project\nstatus: Not Started\narea: \"[[Home]]\""),
    makeItem("projects/Attic.md", "type: project\nstatus: Doing\narea: \"[[Home]]\""),
    makeItem("tasks/Mow.md", "type: task\nstatus: Not Started\nproject: \"[[Garden]]\"\ntags: [home/garden]"),
    makeItem("tasks/Weed.md", "type: task\nstatus: Cancelled\nproject: \"[[Garden]]\"\ntags: [home]"),
    makeItem("tasks/Fix the gate.md", "type: task\nstatus: Blocked\narea: \"[[Home]]\""),
    makeItem("Ta Da/logbook/2026-09/Old chore.md", "type: task\nstatus: Done\narea: \"[[Home]]\""),
])

private func outline(_ tree: TaskTree) -> [String] {
    func lines(_ branch: TaskTree.Branch, depth: Int) -> [String] {
        let pad = String(repeating: "  ", count: depth)
        return ["\(pad)\(branch.parent?.title ?? "Loose tasks") (\(branch.openCount))"]
            + branch.open.map { "\(pad)  \($0.title)" }
            + (branch.completed.isEmpty ? [] : ["\(pad)  Completed: \(branch.completed.map(\.title).joined(separator: ", "))"])
            + branch.projects.flatMap { lines($0, depth: depth + 1) }
    }
    return tree.branches.flatMap { lines($0, depth: 0) }
}

@Test func treeRunsLooseTasksThenLooseProjectsThenAreasWithTheirOwnTasksBeforeTheirProjects() {
    #expect(outline(index.taskTree()) == [
        "Loose tasks (2)",
        "  Loose soon",
        "  Loose later",
        "  Completed: Loose done",
        "Side project (1)",
        "  Side task",
        "Home (2)",
        "  Fix the gate",
        "  Attic (0)",
        "  Garden (1)",
        "    Mow",
        "    Completed: Weed",
        "Work (0)",
    ])
}

@Test func treeLeavesOutLoggedTasksAndClosedProjects() {
    let titles = outline(index.taskTree()).joined()
    #expect(!titles.contains("Old chore"))
    #expect(!titles.contains("Shipped"))
}

@Test func tagFilterKeepsMatchingTasksAndTheBranchesThatLeadToThem() {
    #expect(outline(index.taskTree(filter: TagFilter(picked: ["home"]))) == [
        "Loose tasks (1)",
        "  Loose soon",
        "Home (1)",
        "  Garden (1)",
        "    Mow",
        "    Completed: Weed",
    ])
    #expect(outline(index.taskTree(filter: TagFilter(picked: ["nothing"]))) == ["Loose tasks (0)"])
}
