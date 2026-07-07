#!/usr/bin/env python3
import argparse
import json
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TASKS_PATH = ROOT / ".taskmaster/tasks/tasks.json"
PRD_PATH = ROOT / ".taskmaster/docs/prd.md"
CONFIG_PATH = ROOT / ".taskmaster/config.json"


def fail(message):
    print(f"taskmaster status gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def task_list(data):
    if isinstance(data.get("tasks"), list):
        return data["tasks"], "tasks"
    master = data.get("master")
    if isinstance(master, dict) and isinstance(master.get("tasks"), list):
        return master["tasks"], "master.tasks"
    fail("tasks.json must contain tasks[] or master.tasks[]")


def normalize_dependencies(value):
    if value is None:
        return []
    if isinstance(value, list):
        return value
    fail("task dependencies must be an array when present")


def normalize_id(value, field):
    if isinstance(value, int):
        return value
    if isinstance(value, str) and value.isdigit():
        return int(value)
    fail(f"{field} must be an integer or numeric string")


def validate_tasks(tasks, expected_count):
    if len(tasks) != expected_count:
        fail(f"expected {expected_count} tasks, found {len(tasks)}")

    ids = []
    status_counts = Counter()
    priority_counts = Counter()
    subtask_count = 0
    task_by_id = {}

    for index, task in enumerate(tasks):
        if not isinstance(task, dict):
            fail(f"task at index {index} must be an object")
        task_id = normalize_id(task.get("id"), f"task at index {index} id")
        if task_id in task_by_id:
            fail(f"duplicate task id {task_id}")
        task_by_id[task_id] = task
        ids.append(task_id)

        title = task.get("title")
        if not isinstance(title, str) or not title.strip():
            fail(f"task {task_id} must have a non-empty title")

        status = task.get("status")
        status_counts[status] += 1
        if status != "done":
            fail(f"task {task_id} is not done: {status}")

        priority = task.get("priority")
        priority_counts[priority] += 1
        if priority not in {"high", "medium", "low"}:
            fail(f"task {task_id} has invalid priority: {priority}")

        subtasks = task.get("subtasks") or []
        if not isinstance(subtasks, list):
            fail(f"task {task_id} subtasks must be an array when present")
        subtask_count += len(subtasks)
        for subtask in subtasks:
            if not isinstance(subtask, dict):
                fail(f"task {task_id} contains a non-object subtask")
            subtask_status = subtask.get("status")
            if subtask_status != "done":
                fail(f"task {task_id} subtask {subtask.get('id')} is not done: {subtask_status}")

    expected_ids = list(range(1, expected_count + 1))
    if sorted(ids) != expected_ids:
        fail(f"task ids must be contiguous 1..{expected_count}")

    for task_id, task in task_by_id.items():
        for dependency in normalize_dependencies(task.get("dependencies")):
            dependency = normalize_id(dependency, f"task {task_id} dependency")
            if dependency not in task_by_id:
                fail(f"task {task_id} depends on missing task {dependency}")
            if task_by_id[dependency].get("status") != "done":
                fail(f"task {task_id} depends on unfinished task {dependency}")

    return status_counts, priority_counts, subtask_count


def parse_args():
    parser = argparse.ArgumentParser(
        description="Verify that the TaskMaster PRD task file exists and all expected tasks are done."
    )
    parser.add_argument("--expected-tasks", type=int, default=57, help="Expected TaskMaster task count.")
    return parser.parse_args()


def main():
    args = parse_args()
    if args.expected_tasks <= 0:
        fail("--expected-tasks must be positive")
    if not PRD_PATH.is_file():
        fail(f"missing required file {PRD_PATH.relative_to(ROOT)}")
    if not CONFIG_PATH.is_file():
        fail(f"missing required file {CONFIG_PATH.relative_to(ROOT)}")

    tasks, source = task_list(read_json(TASKS_PATH))
    status_counts, priority_counts, subtask_count = validate_tasks(tasks, args.expected_tasks)
    print(
        "taskmaster status gate passed: "
        f"source={source}, tasks={len(tasks)}, done={status_counts['done']}, "
        f"high={priority_counts['high']}, medium={priority_counts['medium']}, "
        f"low={priority_counts['low']}, subtasks={subtask_count}"
    )


if __name__ == "__main__":
    main()
