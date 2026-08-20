Bottom sheet shell used by edit-item, edit-category, and share sheets. Real app: draggable via the handle (release past 80px dismisses), spring-out easing on close.

```jsx
<BottomSheet open={editing} onClose={cancel} onDone={save}>
  <input placeholder="Item name" style={inputStyle} />
</BottomSheet>
```
