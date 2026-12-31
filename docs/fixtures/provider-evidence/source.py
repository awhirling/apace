"""Evaluate the pinned queue, adapter and host sources without running emitted code."""

from typing import NamedTuple


class Unsupported(Exception):
    """The current symbolic row cannot establish this expression."""


def read_form(line):
    # Drivers check both the canonical source digest and its types before use.
    stack = [[]]
    for token in line.replace("(", "( ").replace(")", " )").split():
        if token == "(":
            stack.append([])
        elif token == ")":
            form = stack.pop()
            stack[-1].append(form)
        else:
            stack[-1].append(int(token) if token.isdecimal() else token)
    (root,) = stack
    (form,) = root
    return form


class Function(NamedTuple):
    inputs: tuple
    targets: dict
    pre: list
    post: list
    body: list


class Program:
    def __init__(self, canonical):
        self.functions = {}
        header, *lines = canonical.decode("ascii").splitlines()
        if header != "(apace 0)":
            raise ValueError("Expected a canonical Apace program")
        for line in lines:
            kind, name, _, _, contract, body = read_form(line)
            if kind != "fn" or name in self.functions:
                raise ValueError("Expected unique function definitions")
            inputs = tuple(param[0] for param in contract[1][1:])
            targets = {alias: target for _, alias, target in body[1:-1]}
            self.functions[name] = Function(inputs, targets, contract[3][1], contract[4][1], body[-1])

    def run(self, entry, frame):
        """Return status, padded output and published length, or None for unknown."""
        used = len(frame)
        if used > 14:
            return None
        padded = tuple(frame) + (0,) * (14 - used)
        try:
            status, (output, count) = Evaluation(self.functions).invoke(entry, (padded, used))
        except Unsupported:
            return None
        return status, output, count


def compare(op, x, y):
    # Keep each unconstrained byte symbolic. Resolve comparisons on intervals
    # and opcode classes only if every member gives the same answer.
    if not isinstance(y, int):
        raise Unsupported
    if isinstance(x, int):
        if op == "eq":
            return x == y
        return x > y if op == "gt" else x <= y
    if x in ("hi1", "hi2", "hi3", "hi4", "hi5", "hi6", "hi7") and y < int(x[2]):
        return op == "gt"
    if op == "eq" and x == "other" and y in (65, 67, 68, 78):
        return False
    if op == "eq" and x == "nonwrite" and y == 87:
        return False
    raise Unsupported


class Evaluation:
    """One call tree, including the contracts of every invoked function."""

    def __init__(self, functions):
        self.functions = functions
        self.remaining = 1024

    def invoke(self, name, args):
        fn = self.functions[name]
        env = dict(zip(fn.inputs, args))
        if not self.expr(fn.pre, fn, env):
            raise Unsupported
        env["result"] = self.expr(fn.body, fn, env)
        if not self.expr(fn.post, fn, env):
            raise Unsupported
        return env["result"]

    def expr(self, node, fn, env):
        self.remaining -= 1
        if self.remaining < 0:
            raise Unsupported
        if isinstance(node, int):
            return node
        if isinstance(node, str):
            return True if node == "true" else env[node]

        op, a = node[0], node[1]
        if op == "let":
            # These checked graphs have no shadowing.
            env[a] = self.expr(node[2], fn, env)
            return self.expr(node[3], fn, env)
        if op == "call":
            args = [self.expr(arg, fn, env) for arg in node[2:]]
            return self.invoke(fn.targets[a], args)
        if op == "loop":
            index, step, finish = node[2:]
            env[a[0]] = self.expr(a[1], fn, env)
            bound = self.expr(index[1][1], fn, env)
            if not isinstance(bound, int) or bound > 7 or step[0] != "next":
                raise Unsupported
            for i in range(bound):
                env[index[0]] = i
                env[a[0]] = self.expr(step[1], fn, env)
            return self.expr(finish[1], fn, env)
        if op == "fill":
            return (self.expr(node[3], fn, env),) * node[2]
        if op == "convert":
            value = self.expr(node[2], fn, env)
            if not isinstance(value, int) or value > 255:
                raise Unsupported
            return value

        x = self.expr(a, fn, env)
        if op == "u32":
            return x
        if op == "not":
            return not x
        if op == "if":
            return self.expr(node[2] if x else node[3], fn, env)
        if op == "and":
            return x and self.expr(node[2], fn, env)
        if op == "or":
            return x or self.expr(node[2], fn, env)
        if op == "first":
            return x[0]
        if op == "second":
            return x[1]
        if op == "len":
            return len(x)

        y = self.expr(node[2], fn, env)
        if op == "pair":
            return x, y
        if op in ("at", "put"):
            if not isinstance(y, int) or y >= len(x):
                raise Unsupported
            if op == "at":
                return x[y]
            return x[:y] + (self.expr(node[3], fn, env),) + x[y + 1:]
        if op in ("eq", "le", "gt"):
            return compare(op, x, y)
        if not isinstance(x, int) or not isinstance(y, int):
            raise Unsupported
        if op == "sub" and x >= y:
            return x - y
        if op == "add" and x + y <= 255:
            return x + y
        if op == "rem" and y > 0:
            return x % y
        raise Unsupported
