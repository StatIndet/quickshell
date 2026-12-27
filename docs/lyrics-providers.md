# Custom HTTP lyrics

In Settings, open the Dynamic Island lyrics section and enable **Custom HTTP lyrics source**.
For a standard response, choose **Direct URL**, paste the endpoint and pick a player.
Clavis detects JSON, LRC, Enhanced LRC, YRC, TTML and plain text.
If a server returns the current player's lyrics, limit it to that player.
An existing direct URL keeps its saved parsing options until you change the address.

Use **Import lyrics source** for a reusable configuration or custom JSON fields.
Clavis validates the file and copies it into the providers folder without overwriting
another file. Review the URL and player, then use **Test connection** to send a GET
request with the draft settings. **Apply** saves your selection. The timing result
reflects the response before simulated highlighting.

**Prefer custom lyrics** tries HTTP after a manually selected cache entry and before
automatic sources. Turn it off to use HTTP for missing lyrics or better timing.
Simulation and source priority are user preferences shared across providers.

## Files

**Open folder** opens `$XDG_CONFIG_HOME/clavis/lyrics/providers/`, normally
`~/.config/clavis/lyrics/providers/`. If set, an absolute `CLAVIS_CONFIG_HOME`
replaces the entire `$XDG_CONFIG_HOME/clavis` prefix.

You can also place files here directly. Use a visible filename ending in `.json`
and UTF-8 JSON up to 64 KiB. Clavis selects one provider by filename. Edits to the
installed file take effect automatically, including changes to the URL. Keep this
directory trusted. Removing, renaming or invalidating the selected file falls back
to the normal lyrics sources until you restore it or choose another one.

## Version 1

A minimal file needs three fields.

```json
{
  "version": 1,
  "name": "Local lyrics",
  "url": "http://127.0.0.1:9000/lyrics"
}
```

The URL must use HTTP or HTTPS with a fixed host, no credentials and no fragment.
Clavis does not follow redirects. URLs are stored in plain text. Avoid secrets.
Placeholders in the path or query send URL-encoded track details to the server.
Supported names are `{title}`, `{artist}`, `{album}`, `{duration}` (seconds),
`{durationMs}` (milliseconds) and `{player}` (MPRIS identifier).

A query endpoint with nested JSON can use the following additional fields.

```json
{
  "version": 1,
  "name": "Example timed lyrics",
  "url": "https://example.org/search?artist={artist}&title={title}",
  "player": "example",
  "format": "json",
  "unit": "s",
  "mapping": {
    "lyrics": "result.rows",
    "text": "caption",
    "translation": "translated",
    "words": "parts",
    "word": "value",
    "start": "begin",
    "end": "finish",
    "offset": "result.shift"
  }
}
```

- Omit `player` for all players. Otherwise use the MPRIS bus name without
  `org.mpris.MediaPlayer2.` or a trailing `.instance123` suffix.
- `format` defaults to `auto`. Other values are `json`, `lrc`, `yrc`, `ttml` and `plain`.
- `unit` sets numeric JSON times to milliseconds (`ms`, default) or seconds (`s`).
- Omit any mapping to use detection for that field. Explicit paths override detection.
  Use dots for nested keys and zero-based array indices, for example `data.0.rows`.
- `lyrics` and `offset` start at the response root. Lyrics may be an array or a string
  containing formatted lyrics. A top-level array is used directly. For structured rows,
  the offset path identifies a number subtracted from timestamps.
- `text`, `translation` and `words` start at each row. `word` starts at each word.
  `start` and `end` use the same paths on rows and words, in absolute track time.
  Clavis can join words when the row has no text. A single fragment per row gives
  line timing only.
- Unknown keys and unsupported versions are rejected. Files contain data only.
  Put custom authentication or multi-request processing in a separate service.

The example mapping reads a response like this one.

```json
{
  "result": {
    "shift": 0,
    "rows": [
      {
        "begin": 1,
        "finish": 3,
        "caption": "Test line",
        "translated": "示例行",
        "parts": [
          {"begin": 1, "finish": 2, "value": "Test "},
          {"begin": 2, "finish": 3, "value": "line"}
        ]
      }
    ]
  }
}
```
