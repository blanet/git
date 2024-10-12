#ifndef PROTOCOL_CAPS_H
#define PROTOCOL_CAPS_H

struct repository;
struct packet_reader;
struct string_list;

int cap_object_info(struct repository *r, struct packet_reader *request, const struct string_list *server_options);

#endif /* PROTOCOL_CAPS_H */
