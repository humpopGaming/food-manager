Round pill button for primary actions (add item/category/list) and CTAs like the Alexa toggle.

```jsx
<PillButton variant="filled" icon={<PlusIcon />} disabled={!inputHasText} onClick={handleAdd} />
<PillButton variant="yellow" label="Enable Amazon Alexa" onClick={enable} />
```

Variants: `filled` (green, dims to `--fm-green-muted` when disabled), `yellow` (brand CTA), `outline` (secondary/cancel, transparent + border).
