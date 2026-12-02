#include <gst/gst.h>
#include <gst/riff/riff-ids.h>
#include <stddef.h>

_Static_assert(offsetof(gst_riff_strf_vids, width) == 4, "RIFF video width");
_Static_assert(offsetof(gst_riff_strf_vids, height) == 8, "RIFF video height");
_Static_assert(offsetof(gst_riff_strf_vids, bit_cnt) == 14, "RIFF video bit count");
_Static_assert(offsetof(gst_riff_strf_vids, num_colors) == 32, "RIFF video color count");
_Static_assert(offsetof(gst_riff_strf_auds, channels) == 2, "RIFF audio channels");
_Static_assert(offsetof(gst_riff_strf_auds, rate) == 4, "RIFF audio rate");
_Static_assert(offsetof(gst_riff_strf_auds, av_bps) == 8, "RIFF audio byte rate");
_Static_assert(offsetof(gst_riff_strf_auds, blockalign) == 12, "RIFF audio alignment");
_Static_assert(offsetof(gst_riff_strf_auds, bits_per_sample) == 14, "RIFF audio bit count");

void sinty_riff_caps_int(GstCaps *caps, const char *key, gint value)
{
	gst_caps_set_simple(caps, key, G_TYPE_INT, value, NULL);
}

void sinty_riff_caps_int_range(GstCaps *caps, const char *key, gint low, gint high)
{
	gst_caps_set_simple(caps, key, gst_int_range_get_type(), low, high, NULL);
}

void sinty_riff_caps_buffer(GstCaps *caps, const char *key, GstBuffer *buffer)
{
	gst_caps_set_simple(caps, key, gst_buffer_get_type(), buffer, NULL);
}

void sinty_riff_caps_rate(GstCaps *caps, gint rate, gint scale)
{
	gst_caps_set_simple(caps, "framerate", gst_fraction_get_type(), rate, scale, NULL);
}

void sinty_riff_caps_rate_range(GstCaps *caps)
{
	gst_caps_set_simple(caps, "framerate", gst_fraction_range_get_type(), 0, 1, G_MAXINT, 1, NULL);
}

GstCaps *sinty_riff_caps_raw(const char *format)
{
	return gst_caps_new_simple("video/x-raw", "format", G_TYPE_STRING, format, NULL);
}

void sinty_riff_caps_size(GstCaps *caps, gint width, gint height)
{
	gst_caps_set_simple(caps, "width", G_TYPE_INT, width, "height", G_TYPE_INT, height, NULL);
}

void sinty_riff_caps_size_range(GstCaps *caps)
{
	GType range = gst_int_range_get_type();
	gst_caps_set_simple(caps, "width", range, 1, G_MAXINT, "height", range, 1, G_MAXINT, NULL);
}

void sinty_riff_caps_mask(GstCaps *caps, guint64 mask)
{
	gst_caps_set_simple(caps, "channel-mask", gst_bitmask_get_type(), mask, NULL);
}

gint *sinty_riff_audio_positions(size_t count)
{
	return g_new(gint, count);
}

void sinty_riff_audio_positions_free(gint *positions)
{
	g_free(positions);
}

GstCaps *sinty_riff_caps_audio_raw(const char *format, gint channels, gint rate,
				 gint has_mask, guint64 mask)
{
	if (has_mask)
		return gst_caps_new_simple("audio/x-raw", "format", G_TYPE_STRING, format,
		                           "layout", G_TYPE_STRING, "interleaved",
		                           "channels", G_TYPE_INT, channels,
		                           "channel-mask", gst_bitmask_get_type(), mask,
		                           "rate", G_TYPE_INT, rate, NULL);
	return gst_caps_new_simple("audio/x-raw", "format", G_TYPE_STRING, format,
	                          "layout", G_TYPE_STRING, "interleaved",
	                          "channels", G_TYPE_INT, channels,
	                          "rate", G_TYPE_INT, rate, NULL);
}

void sinty_riff_caps_audio_rate(GstCaps *caps, gint rate, gint channels)
{
	gst_caps_set_simple(caps, "rate", G_TYPE_INT, rate, "channels", G_TYPE_INT, channels, NULL);
}

char *sinty_riff_caps_name_number(const char *format, gint number)
{
	return g_strdup_printf(format, number);
}

char *sinty_riff_caps_name_prefix(const char *prefix, char *name)
{
	char *result = g_strjoin(prefix, name, NULL);
	g_free(name);
	return result;
}

GstCaps *sinty_riff_caps_new_int(const char *media, const char *key, gint value)
{
	return gst_caps_new_simple(media, key, G_TYPE_INT, value, NULL);
}

GstCaps *sinty_riff_caps_mpeg(gint version, gint layer)
{
	if (layer != 0)
		return gst_caps_new_simple("audio/mpeg", "mpegversion", G_TYPE_INT, version,
		                           "layer", G_TYPE_INT, layer, NULL);
	return gst_caps_new_simple("audio/mpeg", "mpegversion", G_TYPE_INT, version, NULL);
}
