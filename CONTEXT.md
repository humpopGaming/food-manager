# Food Manager

A mobile app for managing a grocery shopping list, with automatic AI-based item categorisation into user-defined categories.

## Language

**Shopping List**:
The single active list of items the user intends to buy. There is only ever one list per device.
_Avoid_: Cart, basket, grocery list

**Item**:
A named thing the user wants to buy. Has a name and belongs to exactly one Category.
_Avoid_: Product, grocery, entry

**Category**:
A user-defined grouping label for Items (e.g. Dairy, Bakery, Produce). The user manages the set of Categories; the app assigns each Item to one automatically.
_Avoid_: Group, section, aisle, tag

**Categorisation**:
The act of assigning an Item to a Category automatically using on-device AI (TinyBERT-4). The user can override the result by moving an Item to a different Category.
_Avoid_: Classification, tagging, sorting

**Strike-through**:
A visual state applied to an Item by tapping it, indicating the user has noted it without removing it from the list. Does not delete the Item.
_Avoid_: Check off, tick, mark as done, collected

**Delete**:
The permanent removal of an Item from the Shopping List, triggered by swiping. An undo action is available immediately after deletion.
_Avoid_: Remove, collect, archive
