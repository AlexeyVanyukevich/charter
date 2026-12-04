# charter — scroll regions in the react lint stack

Status: **approved**, 2026-12-04.

> **This is a decision record, not a description of the system.**
>
> It states what was decided on 2026-12-04, before any of it was built. It is not revised as
> the code moves on.
>
> Read it to learn **why** the `react` stack lets a `<section>` take `tabIndex`. For **what**
> the kit provides today, read `README.md`.

---

## 1. The conflict

A region that scrolls must be reachable by keyboard (WCAG 2.1.1; axe's
`scrollable-region-focusable`), which means `tabIndex={0}` on it. The `react` stack runs
`jsx-a11y/no-noninteractive-tabindex` with its defaults (`tags: []`, `roles: ["tabpanel"]`,
`allowExpressionValues: true`), which flags `<section aria-label="…" tabIndex={0}>`. A project
following the accessibility rule must write a disable comment.

## 2. Options considered

1. **Config option, README and `widgets.md`.** Admit `section` through the rule's `tags`
   option; state the pattern in both documents. Chosen.
2. **Config option and README only.** Leaves the rule text silent on how to write a scroll
   region, so each project rediscovers it.
3. **Documentation only.** Tell projects to write the disable comment with a reason. Every
   scroll region carries a comment for a pattern the kit requires.
4. **Turn the rule off.** Loses the check on every other element.

## 3. Why `tags: ["section"]`

The rule's options are `tags`, `roles` and `allowExpressionValues`. None reads `aria-label`,
and `roles` matches only an explicit `role` attribute, so a `<section>` can be admitted only by
its tag. Admitting more roles was refused: the default `tabpanel` stays, nothing else is added.
The option object lists all three keys so the kept defaults do not depend on the linter's own.

## 4. Cost

Every `<section>` may take `tabIndex`, labelled or not. Lint does not check the label; review
does.
