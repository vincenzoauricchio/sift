# Plugins

A plugin is a folder in `~/.config/sift/plugins` with a `plugin.json`. Sift runs the program named there, and shows the JSON it prints. Any language works.

Plugins are off until you turn on **Allow plugins** in Sift's settings. The settings also show which plugins Sift found, and mistakes in their `plugin.json`. You can remove them there too.

## Example

`~/.config/sift/plugins/hello/plugin.json`:

```json
{
  "name": "Hello",
  "commands": [
    { "id": "greet", "name": "Greet", "symbol": "hand.wave", "run": ["sh", "greet.sh"] }
  ]
}
```

`~/.config/sift/plugins/hello/greet.sh`:

```sh
cat <<'JSON'
{
  "view": {
    "type": "list",
    "sections": [{
      "title": "People",
      "items": [{
        "id": "ada",
        "lines": [
          { "left": [{ "text": "Ada Lovelace" }] },
          { "left": [{ "icon": "checkmark.circle.fill", "text": "Here", "color": "green" }], "right": [{ "tag": "London" }] }
        ],
        "actions": [
          { "title": "Copy Name", "copy": { "text": "Ada Lovelace" } },
          { "title": "Open Article", "shortcut": "cmd+o", "open": "https://en.wikipedia.org/wiki/Ada_Lovelace" }
        ]
      }]
    }]
  }
}
JSON
```

Search for `greet` or `hello`.

## plugin.json

| Key | Meaning |
|---|---|
| `name` | Shown below the commands, and finds them too |
| `image` | Optional [picture](#images) in the plugin's folder, such as its logo. Shown instead of the symbols of the commands |
| `commands[].id` | Unique within the plugin |
| `commands[].name` | What to search for |
| `commands[].symbol` | Optional name of an [SF Symbol](https://developer.apple.com/sf-symbols/) |
| `commands[].run` | The program and its arguments |
| `widgets` | Optional. Like `commands`, with the same keys, for what the plugin shows [above the favorites](#widget) |

## How Sift runs a plugin

- In the plugin's folder, with the `PATH` of your shell.
- `SIFT_DATA` holds the path of a folder where the plugin can keep data.
- Standard input holds `{"values": {…}}`, with what the user entered if they submitted a form.
- If it fails, Sift shows the last line of standard error.
- Sift ends it after 60 seconds, or when the user leaves while a page loads. Actions the user started may finish.
- It doesn't get the access macOS gave Sift, such as Full Disk Access.
- Widgets run [more often, but only while they are visible](#widget).

## Share a plugin

Put the plugin in a Git repository of its own, with `plugin.json` at the top level. Others then paste the address under **Add from Git** in Sift's settings. `https` and `ssh` addresses work, and so do paths on the same Mac.

- The folder gets the name of the repository. Sift uses the default branch.
- Sift only downloads the repository. It doesn't install packages, run a build, or load submodules, so include everything the plugin needs.
- To publish an update, push to that branch. Users get it when they check for updates and agree to the changes. Don't rewrite commits you have pushed, or they have to add the plugin again.
- Keep data in `SIFT_DATA`, not in the plugin's folder. Sift doesn't update a plugin if that would overwrite changed files.

You can also clone a repository into the plugin folder yourself. Updates work the same way.

## What to print

One JSON object. Everything in it is optional.

| Key | Meaning |
|---|---|
| `view` | A list, form, or text to show |
| `widget` | What a [widget](#widget) shows |
| `message` | `{"text": "Merged", "style": "success"}`, or `failure` |
| `copy` | `{"text": "…", "html": "…"}` for the clipboard. `html` is optional |

After an action, a `view` opens as a new page. Without one, the current page loads again, unless the action copied something. A submitted form closes, unless the message is a failure.

To reload a page, Sift runs the call that opened it again: with <kbd>⌘</kbd> <kbd>R</kbd>, after `refresh`, and when the user comes back to it. It never does that for a page that a form or an action with `confirm` opened, so nothing starts twice. Give other actions a `confirm` too if repeating them would do harm.

### List

| Key | Meaning |
|---|---|
| `type` | `"list"` |
| `sections[].title` | Optional |
| `sections[].items` | See below |
| `title`, `placeholder`, `emptyText` | Optional texts |
| `refresh` | Optional seconds until it loads again, at least 1 |
| `search` | Optional arguments, such as `["find"]`, if the plugin should search itself |

An item has an `id`, `lines`, and an optional [`image`](#images), `actions`, and `keywords`. Each line has parts on the `left`, the `right`, or both. A part can have a `text`, an `icon` (SF Symbol), a `tag` (text on a colored background), and a [`progress`](#progress) in one `color`: `primary`, `secondary`, `red`, `orange`, `yellow`, `green`, `blue`, or `purple`.

Actions with an `icon` (SF Symbol) are buttons too, up to three.

Typing filters by everything the lines show, and by the `keywords`.

With `search`, typing doesn't filter. Once the user pauses, Sift runs the command with these arguments and `{"values": {"query": "…"}}` on standard input, and shows the items of the list in the answer. If the user types on, Sift ends that run and starts a new one. An empty field shows the first list again.

### Text

`type` is `"text"`, with a `text` and an optional `title`, `actions`, and `refresh`. Good for logs: if the text grows, Sift stays at the end.

### Form

| Key | Meaning |
|---|---|
| `type` | `"form"` |
| `title` | Optional |
| `fields` | Each has an `id`, a `type`, and an optional `title`, `help`, `placeholder`, and `value` |
| `submit` | `{"title": "Start", "run": ["start"]}` |

| Field type | Value |
|---|---|
| `text`, `multiline`, `password` | Text |
| `checkbox` | `true` or `false` |
| `choice` | One of `choices`. With `"allowsOther": true` the user can also type something else |
| `note` | None, only shows its texts |

### Widget

A widget shows something above the favorites, before the user types, such as the current song or a running build. The user turns on each one in Sift's settings, up to three.

```json
{
  "widget": {
    "image": "cover.png",
    "lines": [
      { "left": [{ "text": "Evening Light" }] },
      { "left": [{ "text": "The Sample Band", "color": "secondary" }] },
      { "left": [{ "progress": { "value": 83, "total": 214, "clock": "running" }, "color": "green" }] }
    ],
    "actions": [
      { "title": "Previous", "icon": "backward.fill", "run": ["previous"] },
      { "title": "Pause", "icon": "pause.fill", "run": ["pause"], "default": true },
      { "title": "Next", "icon": "forward.fill", "run": ["next"] },
      { "title": "Copy Link", "copy": { "text": "https://example.com" } }
    ],
    "refresh": 5
  }
}
```

| Key | Meaning |
|---|---|
| `lines` | Up to three, like those of an item in a list |
| `image` | Optional [picture](#images) beside the lines |
| `actions` | Optional. Those with an `icon` (SF Symbol) are buttons too: up to five, or fewer if there are other widgets |
| `refresh` | Optional seconds until it loads again, at least 1 |

- Without a `widget` in the answer, there is nothing to show, and Sift leaves it out.
- Sift runs it when the search opens and after `refresh`, but only while the user can see it. It ends the program after 10 seconds, or when the user types or closes Sift. Until there is an answer, it shows the last one.
- A click or <kbd>↩</kbd> runs the first action, or the one with `"default": true`. That way, a button in the middle can be the main one. After `run`, Sift shows the `widget` in the answer, or loads it again if there is none. It ignores a `view`.

### Images

The path of a picture in the plugin's folder, or in the one in `SIFT_DATA`. Sift doesn't read others, and doesn't download any. If there is no such picture, it shows the `symbol` of the command or widget.

### Progress

| Key | Meaning |
|---|---|
| `value` | How far it is |
| `total` | Optional, 1 if missing |
| `clock` | Optional. `"running"` or `"paused"` means that both are seconds, and shows them as times. While it is `running`, Sift moves it on by itself, so that the plugin doesn't have to |

### Actions

<kbd>↩</kbd> runs the first action, or the one with `"default": true`. <kbd>⌘</kbd> <kbd>↩</kbd> runs the next one, and <kbd>⌘</kbd> <kbd>K</kbd> shows all. An action has a `title` and one of these:

| Key | What it does |
|---|---|
| `open` | Opens a URL |
| `copy` | Copies, like `copy` above |
| `run` | Runs the command again, with these arguments added to its own |
| `command` | Opens the command of the same plugin with this `id`, such as from a [widget](#widget). Needs Sift 0.10.0 |

If Sift doesn't know what an action does, because it needs a newer version or its key is misspelled, the action stays in its place and only shows a message. For those versions, you can add one of the other keys to the same action, and they use that. Sift 0.10.0 and earlier refuse the whole answer instead, unless there is such a key.

Optional: a `shortcut` such as `"cmd+shift+m"` (`cmd`, `shift`, `opt`, `ctrl`), or `"left"`, `"right"`, or `"space"`, which work alone while the search field is empty, and `confirm`, a question to ask first.
