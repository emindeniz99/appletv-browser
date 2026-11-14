# A hover menu opened by the ring traps Down

Status: open

Found in the owner's site trial (2026-11-14, tvOS 27.2 simulator, main
`2648f83`). The ring places the hidden pointer on its element so hover
effects show. On one site that opens a CSS `:hover` dropdown in the
navigation bar, a list of 20 items. Down then walks through every item, and
it took eight presses to reach the page under the bar. The same happens on
each of the site's pages.

tvOS menus open on Select, not on focus. Proposal: arrows pass by a menu
that opened only because the ring hovered its trigger; Select on the
trigger opens it, and Down enters it after that.

Next: decide the rule, then a fixture with a hover dropdown in a bar above
a grid, and a test that Down from the trigger reaches the grid in one press.
