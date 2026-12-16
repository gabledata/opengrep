def f(x):
    # ERROR:
    match x:
        case Box({1: v} as inner):
            print(v)

def g(x):
    # ERROR:
    match x:
        case Box({"a": a, 1: v} as inner):
            print(v)

def h(x):
    match x:
        case Box({2: v} as inner):
            print(v)
