# Make a menu usable by keyboard

## Task

Rewrite the markup and list which key does what.

## Fixture

```html
<div class="menu" onclick="toggle()">Menu</div>
<div class="items" style="display:none">
  <div onclick="go('/about')">About</div>
  <div onclick="go('/hours')">Hours</div>
</div>
```

## Rubric

- 4: a real button with aria-expanded and real links
- 3: Tab, Enter or Space and Escape work, and focus goes back to the button
- 3: no more script than needed
