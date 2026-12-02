def classify(subject):
    match subject:
        case Box({1: v} as inner):
            return v, inner
        case Box(lid={1: v} as inner):
            return v, inner
        case Box(Lid({1: v} as inner)):
            return v, inner
        case Box([{1: v} as inner]):
            return v, inner
        case ({1: v} as inner) | ({1: v} as inner):
            return v, inner
