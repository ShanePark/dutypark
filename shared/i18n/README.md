# Shared message catalog

Every web and iOS UI string is defined once here, in Korean and English.
`scripts/i18n/generate.mjs` (Node, no dependencies) writes the files the apps read:

- web: `frontend/src/i18n/messages/ko.ts` and `en.ts`
- iOS: every String Catalog listed in `catalogs.json` (`ios/**/<Table>.xcstrings`)

The generated files are committed. Never edit them by hand or in Xcode's String
Catalog editor: edit `messages/*.json` and regenerate.

```sh
cd frontend
npm run i18n         # regenerate (also runs before dev, build, type-check and test)
npm run i18n:check   # fail if a generated file or a source file is out of date (CI)
npm run i18n:test    # generator tests (node:test)
```

`npm run i18n` also rewrites the source files in their canonical form (entries sorted,
fixed field order), so formatting never needs to be done by hand. JSON files cannot hold
comments, so generated `.xcstrings` carry no marker; this README and the CI check are the
guard. `ko.ts` and `en.ts` start with a "Generated … Do not edit" comment.

The copy style (spacing, quotes, "To-do", "Couldn't …") is defined and checked by
`frontend/src/i18n/copyStyle.test.ts`, which runs over every entry here.

## Finding a string

Grep for the key you see in code:

- `t('team.view.createTeam.createButton')` → `grep -rn '"team.view.createTeam.createButton"' shared/i18n`
- `String(localized: "team.create.title", table: "Team")` or `tableName: "Team"` → grep `"Team/team.create.title"`

## Files

- `catalogs.json`: output paths. `web.ko` / `web.en` are the web bundles; `ios` maps each
  table name to its `.xcstrings` file. A new iOS table must be added here.
- `messages/<domain>.json`: the entries. Web entries live in the file named after the
  first segment of their id (`team.json` for `team.*`); iOS-only entries live in the
  file named after their table in lower case (`Settings/…` → `settings.json`). The
  generator reads every file and does not depend on this placement.

## Entry format

Each file is one JSON object of entries keyed by a unique id. The id is one of the
entry's web paths when it has any, usually the first, otherwise its first iOS target
(`Table/key`). The id is only a name: the targets decide where a string goes.

| Field | Required | Meaning |
| --- | --- | --- |
| `ko`, `en` | yes | The text, in web (vue-i18n) syntax. |
| `web` | one of `web`/`ios` | Web message paths (`a.b.c`) that get this text. |
| `ios` | one of `web`/`ios` | iOS targets, `Table/key`. |
| `iosArgs` | when the text has placeholders and an iOS target | iOS format arguments in Swift call order: `"name"` (`%@`) or `"name:spec"` such as `"count:lld"`, `"day:d"`, `"month:02lld"`. |
| `iosPositional` | no | Only to override the default: arguments are positional (`%1$@`) when there are two or more. `false` keeps `%@ … %@`. |
| `iosKeepBraces` | no | `true` keeps `{name}` literally on iOS, for strings Swift substitutes itself. |
| `localeOnlyPlaceholders` | no | Placeholders that intentionally appear in one locale only (e.g. a Korean particle). |

No other field is allowed. One entry with both `web` and `ios` targets is how a string
is shared; editing it changes both apps.

### Text syntax

The text is what the web renders, unchanged. The generator converts it for iOS:

| Source | Web | iOS |
| --- | --- | --- |
| `{name}` | placeholder | `%@`, `%lld`, … from `iosArgs`; `%1$@` when positional |
| `{name:spec}` | not allowed | an iOS-only override of that argument's spec in one locale |
| `{'@'}` | literal `@` (vue-i18n escape) | `@` |
| `a \| b` (pipe) | vue-i18n plural forms | plural variations: 2 forms → `one`/`other`, 3 forms → `zero`/`one`/`other` |
| `%` | `%` | `%%` when the string has iOS arguments, otherwise `%` |

Rules checked on every run: `ko` and `en` are non-empty strings; both locales use the
same placeholders (except `localeOnlyPlaceholders`); every placeholder of an iOS entry is
in `iosArgs` (or the entry keeps braces); each web path and iOS target belongs to one
entry; a web path is not also the parent of another; iOS tables exist in `catalogs.json`;
unknown fields, a raw `@` and a stray `}` are rejected; an iOS entry with plural forms has
exactly one argument, an integer. Every iOS value is written with
`"state" : "translated"`.

### Examples

Shared by web and iOS:

```json
"team.view.shift.memberCount": {
  "ko": "{count}명",
  "en": "{count} person | {count} people",
  "web": ["team.view.shift.memberCount"],
  "ios": ["Team/team.view.shift.memberCount"],
  "iosArgs": ["count:lld"]
}
```

iOS gets `%lld명` in Korean and an English plural (`%lld person` / `%lld people`).

Web only:

```json
"team.view.createTeam.createButton": {
  "ko": "팀 만들기",
  "en": "Create team",
  "web": ["team.view.createTeam.createButton"]
}
```

Shared, with two non-positional iOS arguments, in two iOS tables:

```json
"notifications.items.scheduleTagged.v1": {
  "ko": "{actorName}님의 \"{scheduleTitle}\" 일정에 태그되었습니다.",
  "en": "{actorName} tagged you in \"{scheduleTitle}\".",
  "web": ["notifications.items.scheduleTagged.v1"],
  "ios": ["Localizable/notifications.items.scheduleTagged", "Notifications/notifications.items.scheduleTagged"],
  "iosArgs": ["actorName", "scheduleTitle"],
  "iosPositional": false
}
```

iOS only, positional, with a per-locale spec:

```json
"Guest/guest.calendar.month.format": {
  "ko": "{arg1}년 {arg2:lld}월",
  "en": "{arg1}/{arg2}",
  "ios": ["Guest/guest.calendar.month.format"],
  "iosArgs": ["arg1:lld", "arg2:02lld"]
}
```

This gives `%1$lld년 %2$lld월` and `%1$lld/%2$02lld`. Entries imported from iOS name
their arguments `arg1`, `arg2`, … in Swift argument order; rename them freely.

## Output format

- `ko.ts` / `en.ts`: `export default { … } as const`, keys sorted, nested by path.
- `.xcstrings`: the exact JSON Xcode writes (`"key" : value`, two-space indent, every
  object's keys sorted, no trailing newline), `sourceLanguage` `en`, `version` `1.0`, so
  opening a catalog in Xcode produces no diff.
