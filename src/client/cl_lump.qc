/*
  P2720: walking the map's entity text. Lump_Walk("", "class1 class2* @named") starts a getentitytoken walk that
  only has to meet those entities: a trailing * matches any ending, @named any with a targetname, @brush any with a
  brush model of the map's own, @io any with an output. The same builtin as getentitytoken: an engine without the
  second argument walks everything, and the engine always returns the map's first entity. So a walk still tests each
  entity it is handed, and "met any at all" still means the text was readable.
*/
string(string from, string wanted) Lump_Walk = #355;
