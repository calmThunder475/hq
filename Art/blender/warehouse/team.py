"""The 32 employees: department, default look, how the human version looks, and their one prop."""
import math

import hall
from base import at, ball, bar, box, cyl, slab, tube
from paint import glass, plain
from people import person
import things as T
from toolbots import cog, disc, ring, toolbot

# role: (label, department, default look, prop, (skin, hair, cut))
TEAM = {
    "ceo": ("CEO", "Leadership", "human", "baton", (2, 5, "short")),
    "chief_of_staff": ("Chief of staff", "Leadership", "human", "planner", (0, 1, "bun")),
    "product_manager": ("Product manager", "Product", "human", "tablet", (1, 0, "bob")),
    "business_analyst": ("Business analyst", "Product", "toolbot", "cards", (4, 2, "quiff")),
    "ux_researcher": ("UX researcher", "Product", "human", "book", (3, 3, "curly")),
    "ui_ux_designer": ("UI/UX designer", "Design", "human", "stylus", (4, 0, "long")),
    "brand_designer": ("Brand designer", "Design", "human", "palette", (1, 3, "curly")),
    "tech_lead": ("Tech lead", "Engineering", "human", "roll", (0, 2, "quiff")),
    "frontend_developer": ("Frontend developer", "Engineering", "toolbot", "laptop", (2, 3, "bun")),
    "backend_developer": ("Backend developer", "Engineering", "toolbot", "mug", (4, 1, "short")),
    "mobile_developer": ("Mobile developer", "Engineering", "toolbot", "phone", (0, 4, "bob")),
    "devops_engineer": ("DevOps engineer", "Engineering", "toolbot", "wrench", (3, 3, "short")),
    "security_engineer": ("Security engineer", "Engineering", "toolbot", "lock", (1, 5, "bob")),
    "qa_engineer": ("QA engineer", "Engineering", "toolbot", "lens", (4, 0, "curly")),
    "technical_writer": ("Technical writer", "Engineering", "toolbot", "manual", (2, 3, "long")),
    "data_analyst": ("Data analyst", "Data", "toolbot", "chart", (0, 5, "short")),
    "data_engineer": ("Data engineer", "Data", "toolbot", "belt", (1, 0, "quiff")),
    "ml_engineer": ("ML engineer", "Data", "toolbot", "bulb", (3, 3, "bun")),
    "market_researcher": ("Market researcher", "Business", "toolbot", "paper", (4, 4, "long")),
    "financial_analyst": ("Financial analyst", "Business", "toolbot", "calculator", (2, 3, "short")),
    "operations_manager": ("Operations manager", "Business", "toolbot", "keys", (0, 1, "curly")),
    "strategy": ("Strategy", "Business", "human", "roll", (3, 3, "bob")),
    "marketing_manager": ("Marketing manager", "Marketing & sales", "human", "poster", (0, 4, "quiff")),
    "content_writer": ("Content writer", "Marketing & sales", "toolbot", "pad", (1, 0, "bun")),
    "seo_specialist": ("SEO specialist", "Marketing & sales", "toolbot", "compass", (4, 2, "short")),
    "social_media_manager": ("Social media manager", "Marketing & sales", "toolbot", "megaphone", (2, 3, "curly")),
    "sales_representative": ("Sales representative", "Marketing & sales", "human", "case", (4, 1, "short")),
    "customer_support": ("Customer support", "Marketing & sales", "human", "headset", (1, 2, "long")),
    "hr_recruiter": ("HR / recruiter", "People & admin", "human", "folder", (3, 3, "bun")),
    "legal_assistant": ("Legal assistant", "People & admin", "human", "law", (0, 5, "bob")),
    "executive_assistant": ("Executive assistant", "People & admin", "human", "planner", (1, 1, "quiff")),
    "intern": ("Intern", "People & admin", "toolbot", "backpack", (4, 4, "curly")),
}
# A muted form of each department's colour, for a top
CLOTH = {"Leadership": "#3B465C", "Product": "#6F8A69", "Design": "#7D6A90", "Engineering": "#557690", "Data": "#57857F",
         "Business": "#84835A", "Marketing & sales": "#A06A7E", "People & admin": "#8CA1B2"}


def accent(role):
    return hall.ACCENT[TEAM[role][1]]


def _front(kind, tone):
    """What is held in front with both hands, about (0, 0.3, 1.1)."""
    paper, dark = plain("#FBF8EF", 0.75), plain("#26282A", 0.4)
    with at(0, 0.35, 1.07):
        if kind in ("tablet", "stylus"):
            box((0.24, 0.32, 0.012), (0, 0.0, 0), dark, rot=(35, 0, 0), bevel=0.005)
            if kind == "stylus":
                bar((0.1, -0.02, 0.05), (0.17, -0.06, 0.2), 0.008, plain(tone, 0.4))
        elif kind == "laptop":
            box((0.34, 0.23, 0.014), (0, 0, 0), plain("#B9BABC", 0.35, 0.7)), box((0.34, 0.22, 0.009), (0, 0.15, 0.0), plain("#B9BABC", 0.35, 0.7), rot=(72, 0, 0))
        elif kind in ("chart", "paper", "poster", "manual", "book", "pad", "cards"):
            wide, high = {"chart": (0.36, 0.27), "paper": (0.46, 0.32), "poster": (0.4, 0.54), "manual": (0.36, 0.25), "book": (0.28, 0.2), "pad": (0.2, 0.28), "cards": (0.16, 0.11)}[kind]
            if kind in ("manual", "book", "paper"):
                for s in (-1, 1):
                    box((wide / 2, 0.012, high), (s * wide / 4, 0.03, -0.03), plain(tone, 0.5) if kind != "paper" else paper, rot=(-24, 0, s * 16), bevel=0.002)
                    if kind == "paper":
                        for k in range(5):
                            box((wide / 2 - 0.05, 0.004, 0.014), (s * wide / 4, 0.034 + k * 0.022, 0.02 + k * 0.048), plain("#6E6F72", 0.8), rot=(-24, 0, s * 16), bevel=0)
            else:
                for i in range(4 if kind == "cards" else 1):
                    box((wide, 0.008, high), ((i - 1.5) * 0.045 if kind == "cards" else 0, 0.03 + i * 0.006, -0.03), paper if kind != "poster" else plain(tone, 0.6), rot=(-20, (i - 1.5) * 12 if kind == "cards" else 0, 0), bevel=0)
                if kind == "chart":
                    for i, h in enumerate((0.07, 0.12, 0.1, 0.17)):
                        box((0.045, 0.006, h), (-0.1 + i * 0.066, 0.045, 0.0), plain(tone, 0.5), rot=(-20, 0, 0), bevel=0)
                if kind == "poster":
                    disc(0.1, 0.012, (0, 0.14, 0.27), plain("#F1E3BE", 0.6), (70, 0, 0)), box((0.28, 0.008, 0.04), (0, 0.07, 0.06), paper, rot=(-20, 0, 0), bevel=0)
                if kind == "pad":
                    bar((0.1, 0.02, 0.1), (0.16, -0.04, 0.24), 0.007, dark)
        elif kind in ("planner", "folder", "law"):
            size = {"planner": (0.22, 0.03, 0.28), "folder": (0.32, 0.025, 0.24), "law": (0.24, 0.07, 0.3)}[kind]
            box(size, (0, -0.02, -0.07), plain({"planner": "#33415C", "folder": "#D8BE86", "law": "#6B2F2A"}[kind], 0.55), rot=(-12, 0, 0), bevel=0.006)
            box((size[0] * 0.55, 0.004, 0.05), (0, size[1] / 2 - 0.012, 0.09), plain(tone if kind != "law" else "#C9A45C", 0.5), rot=(-12, 0, 0), bevel=0)
        elif kind == "calculator":
            box((0.15, 0.025, 0.23), (0, 0, -0.04), dark, rot=(-25, 0, 0), bevel=0.006), box((0.12, 0.006, 0.045), (0, 0.075, 0.12), plain("#C9D6C2", 0.4), rot=(-25, 0, 0), bevel=0)
            for i in range(12):
                box((0.024, 0.01, 0.02), (-0.04 + (i % 3) * 0.04, 0.018 + (i // 3) * 0.013, -0.015 + (i // 3) * 0.031), paper, rot=(-25, 0, 0), bevel=0)


def _hand(kind, tone):
    """What is held up in the right hand, at about (0.1, 0.25, 1.2)."""
    metal, wood = plain("#B9B7B0", 0.28, 0.85), T.timber("z")
    with at(0.09, 0.3, 1.2):
        if kind == "baton":
            bar((0, 0, 0), (0.16, 0.12, 0.3), 0.006, plain("#FBF7EC", 0.4)), ball(0.02, (0, 0, 0), wood)
        elif kind == "roll":
            bar((-0.2, 0.03, -0.1), (0.26, 0.03, 0.16), 0.036, plain("#5F86AE" if tone == hall.ACCENT["Engineering"] else "#EADFC6", 0.7), 20), bar((0.0, 0.03, 0.013), (0.03, 0.03, 0.03), 0.039, plain(tone, 0.5), 20)
        elif kind == "mug":
            cyl(0.045, 0.1, (0, 0.02, -0.02), plain(tone, 0.35), bevel=0.005), ring(0.028, 0.008, (0.055, 0.02, 0.03), plain(tone, 0.35))
        elif kind == "phone":
            box((0.085, 0.012, 0.17), (0, 0.02, -0.02), plain("#26282A", 0.3), rot=(-10, 0, 0), bevel=0.005)
        elif kind == "wrench":
            bar((0, 0.02, -0.08), (0, 0.02, 0.2), 0.016, metal), tube([(0.045 * math.cos(math.radians(a)), 0.02, 0.24 + 0.045 * math.sin(math.radians(a))) for a in range(130, 411, 20)], 0.018, metal)
        elif kind == "lock":
            box((0.13, 0.05, 0.11), (0, 0.03, -0.03), plain("#C49A4E", 0.3, 0.6), bevel=0.014), tube([(-0.04, 0.03, 0.07)] + [(0.04 * math.cos(math.radians(a)), 0.03, 0.11 + 0.04 * math.sin(math.radians(a))) for a in range(180, -1, -20)] + [(0.04, 0.03, 0.07)], 0.011, metal)
        elif kind == "lens":
            bar((0, 0.02, -0.08), (0, 0.02, 0.08), 0.015, wood), ring(0.085, 0.011, (0, 0.02, 0.17), plain(tone, 0.4)), ball(0.08, (0, 0.02, 0.17), glass("#DCEBEE", 2.0), (1, 0.12, 1))
        elif kind == "bulb":
            cyl(0.025, 0.06, (0, 0.02, 0), plain("#B98F4A", 0.3, 0.8)), ball(0.062, (0, 0.02, 0.115), glass("#F0E6C4", 2.4), (1, 1, 1.1)), ball(0.012, (0, 0.02, 0.11), plain("#F2D9A0", 0.4))
        elif kind == "keys":
            ring(0.05, 0.006, (0, 0.03, -0.04), metal)
            for a in (-25, 0, 25):
                box((0.022, 0.006, 0.1), (math.sin(math.radians(a)) * 0.09, 0.03, -0.18), plain("#B98F4A", 0.3, 0.8), rot=(0, a * -1, 0), bevel=0)
        elif kind == "compass":
            disc(0.06, 0.024, (0, 0.03, 0.04), plain("#B98F4A", 0.3, 0.8)), disc(0.05, 0.027, (0, 0.03, 0.04), plain("#FBF8EF", 0.5)), bar((-0.02, 0.046, 0.01), (0.02, 0.046, 0.07), 0.005, plain("#A8492F", 0.4))
        elif kind == "megaphone":
            cyl(0.03, 0.28, (0.13, 0.04, -0.06), plain("#F1EDE2", 0.4), rot=(-20, 68, 0), top=0.1, sides=32)
        elif kind == "palette":
            slab([(0.17 * math.cos(i * 0.262), 0.12 * math.sin(i * 0.262)) for i in range(24)], [], 0.014, wood, (-0.17, 0.02, -0.05), (62, 0, 0))
            for i, c in enumerate(("#B5443A", "#D99A2B", "#5F8A5B", "#3F6C94", tone)):
                ball(0.022, (-0.27 + i * 0.05, 0.045 - 0.01 * (i % 2), -0.02 + 0.035 * (i % 2)), plain(c, 0.3), (1, 0.6, 0.8))
            bar((0.0, 0, -0.03), (0.06, 0.02, 0.2), 0.007, wood)


def _worn(kind, tone, high):
    dark = plain("#26282A", 0.45)
    if kind == "headset":
        tube([(0.092 * math.cos(a), 0.02, high + 0.03 + 0.1 * math.sin(a)) for a in [i * math.pi / 14 for i in range(15)]], 0.009, dark)
        for s in (-1, 1):
            ball(0.042, (s * 0.09, 0.024, high + 0.005), dark, (0.5, 0.9, 1))
        tube([(-0.095, 0.04, high - 0.01), (-0.085, 0.1, high - 0.05), (-0.035, 0.125, high - 0.062)], 0.005, dark), ball(0.012, (-0.03, 0.127, high - 0.062), dark)
    elif kind == "backpack":
        box((0.3, 0.16, 0.42), (0, -0.2, 1.0), plain(tone, 0.8), bevel=0.05, segments=4), box((0.22, 0.05, 0.17), (0, -0.29, 1.03), plain("#5B5E62", 0.8), bevel=0.02)
        for s in (-1, 1):
            tube([(s * 0.12, -0.13, 1.42), (s * 0.13, 0.03, 1.46), (s * 0.13, 0.118, 1.3), (s * 0.14, 0.09, 1.08), (s * 0.15, -0.12, 1.02)], 0.014, plain("#5B5E62", 0.8))
    elif kind == "belt":
        tube([(0.17 * math.cos(i * 0.4488), 0.128 * math.sin(i * 0.4488), 0.96) for i in range(14)], 0.018, plain("#6B4A34", 0.6), closed=True)
        for x in (-0.13, 0.13):
            box((0.09, 0.06, 0.13), (x, 0.115, 0.83), plain("#8A5A38", 0.6), bevel=0.01), bar((x, 0.125, 0.94), (x, 0.13, 1.04), 0.012, plain("#A8492F", 0.4))
    elif kind == "case":
        box((0.42, 0.11, 0.3), (0.24, 0.07, 0.55), plain("#8A5A38", 0.5), bevel=0.015), tube([(0.18, 0.07, 0.85), (0.19, 0.07, 0.9), (0.29, 0.07, 0.9), (0.3, 0.07, 0.85)], 0.01, plain("#5F3B24", 0.5))


FRONT = ("tablet", "stylus", "laptop", "chart", "paper", "poster", "manual", "book", "pad", "cards", "planner", "folder", "law", "calculator")
HAND = ("baton", "roll", "mug", "phone", "wrench", "lock", "lens", "bulb", "keys", "compass", "megaphone", "palette")


def human(role, pose=None, thing=None):
    """The human look. Without a pose they stand and show their prop."""
    _, dept, _, held, (skin, hair, cut) = TEAM[role]
    i, tone = list(TEAM).index(role), accent(role)
    show = pose is None
    if show:
        pose = "tablet" if held in FRONT else "mug" if held in HAND else "stand"
    person(pose, skin, hair, cut, CLOTH[dept], i % 5, (1.0, 0.93, 1.06)[i % 3], (1.0, 0.97, 1.03)[(i // 2) % 3], thing=thing if thing else "headphones" if held == "headset" and not show else None,
           wear=("shirt", "jacket", "knit")[i % 3])
    if show:
        _front(held, tone), _hand(held, tone), _worn(held, tone, 1.62 * (1.0, 0.97, 1.03)[(i // 2) % 3])


def bot(role, state="work", pose="rest", new=False, docked=False):
    toolbot(role, accent(role), state, pose, new, docked)
