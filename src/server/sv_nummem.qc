/* Patch 2774: memory for numbers.
   The engine finds dead strings by reading every word of the script's memory, copied first so that the game can go on.
   A player's rewind rows are 3 MB of numbers: with 31 players a lobby's 12 MB became 112, and the copy stopped it for
   10 to 25 ms about once a second. A block from here is one the script promises never to put a string in, so it is
   neither copied nor read. An engine without the builtin reads it as before. */
float(__variant *ptr) memnostrings = #0;

__variant*(int bytes) SV_NumAlloc =
{
	local __variant *block;
	block = memalloc(bytes);
	if (block)
	if (checkbuiltin(memnostrings))
		memnostrings(block);
	return block;
};
