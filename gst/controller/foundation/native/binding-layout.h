#pragma once

#include <gst/controller/gstdirectcontrolbinding.h>

typedef struct {
	GstDirectControlBinding *self;
	GstControlSource *source;
	const char *property;
	GValue *current;
	double *last;
	GstDirectControlBindingConvertGValue box;
} DirectSyncState;

static inline DirectSyncState direct_sync_state(GstDirectControlBinding *binding)
{
	return (DirectSyncState) {
		.self = binding,
		.source = binding->cs,
		.property = binding->parent.name,
		.current = &binding->cur_value,
		.last = &binding->last_value,
		.box = binding->convert_g_value,
	};
}
