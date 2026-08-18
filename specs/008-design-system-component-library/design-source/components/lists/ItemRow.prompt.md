Shopping-list item row — checkbox, name, tabular qty/unit, optional note, drag grip.

```jsx
<ItemRow name="Whole milk" qty="2 L" note="Not 2%" checked={false} onToggle={toggle} />
```

In the real app this row also supports swipe-right-to-check (green reveal), swipe-left-to-delete (red reveal), and long-press-to-drag — omitted here as this is a static recreation.
