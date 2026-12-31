// Reads the light of the sun or the sky from the text a map gives for it.
// The text is a grey, a colour, a colour with strength, or two sets of colour
// with strength, the second one for HDR. The word count tells which it is.
// The result is the light as red, green and blue, where 1 is full brightness
// and more is allowed. '-1 -1 -1' means the text holds no light.
vector(string text, float hdr) Sun_LightText =
{
	local float count, first, strength;
	local vector colour, light;

	count = tokenize(text);
	first = 0;
	strength = 255;

	// two sets: pick one, from here on it is read like a single set of four
	if (count == 8)
	{
		if (hdr != 0)
			first = 4;
		count = 4;
	}

	// an empty text has no words and ends here too
	if (count != 1 && count != 3 && count != 4)
		return '-1 -1 -1';

	colour_x = stof(argv(first));
	if (count == 1)
	{
		// one number is a grey
		colour_y = colour_x;
		colour_z = colour_x;
	}
	else
	{
		colour_y = stof(argv(first + 1));
		colour_z = stof(argv(first + 2));
	}

	if (count == 4)
		strength = stof(argv(first + 3));

	// checked before pow, which cannot take a number below 0 here
	if (colour_x < 0 || colour_y < 0 || colour_z < 0 || strength < 0)
		return '-1 -1 -1';

	// from the numbers of the map to real light, with no limit at the top
	light_x = pow(colour_x / 255, 2.2);
	light_y = pow(colour_y / 255, 2.2);
	light_z = pow(colour_z / 255, 2.2);
	return light * (strength / 255);
};
