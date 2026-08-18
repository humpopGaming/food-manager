Row primitive for Settings and context-menu lists. Group 3-5 inside a `--fm-surface-card` block with `--fm-border` divider between rows and no radius.

```jsx
<SettingsRow label="Version" value="2.4.1" />
<SettingsRow label="10 minutes" selected onClick={() => setTimer(10)} />
<SettingsRow label="Delete list" danger onClick={handleDelete} />
```
