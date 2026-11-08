# Nothing focused after Home in the menu

Status: fixed (b239828, 50d70da)

The start page opened with no visible focus and no press moved. Focus had
stayed on the browsing surface under the fading-in start page. Fixed in
`b239828` and properly in the focus work merged in `50d70da` (the covered
surface refuses focus, a guard checks where focus is, 16 simulator focus
tests).
