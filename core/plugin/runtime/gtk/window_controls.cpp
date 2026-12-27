#include <gtk/gtk.h>
#include <gio/gunixinputstream.h>

#include <QJsonDocument>
#include <QJsonObject>
#include <QString>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <initializer_list>
#include <unistd.h>

namespace {

GtkWidget *windowControls(GtkWidget *widget, GtkPackType side)
{
    if (GTK_IS_WINDOW_CONTROLS(widget) && gtk_window_controls_get_side(GTK_WINDOW_CONTROLS(widget)) == side)
        return widget;
    for (auto *child = gtk_widget_get_first_child(widget); child;
         child = gtk_widget_get_next_sibling(child)) {
        if (auto *controls = windowControls(child, side))
            return controls;
    }
    return nullptr;
}

QString buttonName(GtkWidget *button)
{
    for (const char *name : {"minimize", "maximize", "close"}) {
        if (gtk_widget_has_css_class(button, name))
            return QString::fromLatin1(name);
    }
    return {};
}

bool updateHover(GtkWidget *widget, const QString &name)
{
    bool hovered = GTK_IS_BUTTON(widget) && !name.isEmpty() && buttonName(widget) == name;
    for (auto *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child))
        hovered |= updateHover(child, name);
    if (hovered)
        gtk_widget_set_state_flags(widget, GTK_STATE_FLAG_PRELIGHT, FALSE);
    else
        gtk_widget_unset_state_flags(widget, GTK_STATE_FLAG_PRELIGHT);
    return hovered;
}

void refreshStyle(GtkWidget *widget)
{
    // Refresh every CSS node, including images styled through button:hover > image.
    GdkRGBA color;
    gtk_widget_get_color(widget, &color);
    gtk_widget_queue_resize(widget);
    gtk_widget_queue_draw(widget);
    for (auto *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child))
        refreshStyle(child);
}

QJsonObject frameFor(GtkWidget *controls, GskRenderer *renderer, double scale)
{
    if (!controls || gtk_window_controls_get_empty(GTK_WINDOW_CONTROLS(controls)))
        return {};

    auto *parent = gtk_widget_get_parent(controls);
    graphene_rect_t bounds;
    if (!gtk_widget_compute_bounds(controls, parent, &bounds))
        return {};

    QJsonObject buttons;
    for (auto *button = gtk_widget_get_first_child(controls); button;
         button = gtk_widget_get_next_sibling(button)) {
        graphene_rect_t area;
        const auto name = buttonName(button);
        if (name.isEmpty() || !gtk_widget_compute_bounds(button, parent, &area))
            continue;
        buttons[name] = QJsonObject{{"x", area.origin.x - bounds.origin.x},
                                    {"y", area.origin.y - bounds.origin.y},
                                    {"width", area.size.width},
                                    {"height", area.size.height}};
    }

    auto *snapshot = gtk_snapshot_new();
    gtk_snapshot_scale(snapshot, scale, scale);
    gtk_widget_snapshot_child(parent, controls, snapshot);
    auto *node = gtk_snapshot_free_to_node(snapshot);
    if (!node)
        return {};

    graphene_rect_t painted;
    gsk_render_node_get_bounds(node, &painted);
    // Include focus outlines and any shadows extending outside the GTK allocation.
    const auto x = std::floor(std::min(bounds.origin.x * scale, double(painted.origin.x)));
    const auto y = std::floor(std::min(bounds.origin.y * scale, double(painted.origin.y)));
    const auto right = std::ceil(std::max((bounds.origin.x + bounds.size.width) * scale,
                                          double(painted.origin.x + painted.size.width)));
    const auto bottom = std::ceil(std::max((bounds.origin.y + bounds.size.height) * scale,
                                           double(painted.origin.y + painted.size.height)));
    graphene_rect_t viewport;
    graphene_rect_init(&viewport, x, y, right - x, bottom - y);
    auto *texture = gsk_renderer_render_texture(renderer, node, &viewport);
    gsk_render_node_unref(node);
    if (!texture)
        return {};

    auto *png = gdk_texture_save_to_png_bytes(texture);
    g_object_unref(texture);
    if (!png)
        return {};
    gsize size = 0;
    const auto *data = static_cast<const char *>(g_bytes_get_data(png, &size));
    const auto image = QStringLiteral("data:image/png;base64,") +
                       QString::fromLatin1(QByteArray::fromRawData(data, size).toBase64());
    g_bytes_unref(png);
    return {{"width", bounds.size.width},
            {"height", bounds.size.height},
            {"buttons", buttons},
            {"image", image},
            {"imageX", x / scale - bounds.origin.x},
            {"imageY", y / scale - bounds.origin.y},
            {"imageWidth", (right - x) / scale},
            {"imageHeight", (bottom - y) / scale}};
}

class WindowControlsRenderer {
  public:
    WindowControlsRenderer()
        : m_window(gtk_window_new()), m_header(gtk_header_bar_new()), m_renderer(gsk_cairo_renderer_new()),
          m_loop(g_main_loop_new(nullptr, FALSE))
    {
        gtk_widget_set_direction(m_window, GTK_TEXT_DIR_LTR);
        gtk_window_set_titlebar(GTK_WINDOW(m_window), m_header);
        // Root the real GTK widgets for CSS and layout, without presenting a second window.
        gtk_widget_map(m_header);
        auto *source = g_unix_input_stream_new(STDIN_FILENO, FALSE);
        m_input = g_data_input_stream_new(source);
        g_object_unref(source);
    }

    ~WindowControlsRenderer()
    {
        if (m_renderSource)
            g_source_remove(m_renderSource);
        g_signal_handlers_disconnect_by_data(gtk_settings_get_default(), this);
        g_signal_handlers_disconnect_by_data(gtk_icon_theme_get_for_display(gdk_display_get_default()), this);
        g_object_unref(m_input);
        if (gsk_renderer_is_realized(m_renderer))
            gsk_renderer_unrealize(m_renderer);
        g_object_unref(m_renderer);
        gtk_widget_unmap(m_header);
        gtk_window_destroy(GTK_WINDOW(m_window));
        g_main_loop_unref(m_loop);
    }

    bool run()
    {
        GError *error = nullptr;
        if (!gsk_renderer_realize_for_display(m_renderer, gdk_display_get_default(), &error)) {
            g_printerr("Clavis GTK window controls: %s\n", error->message);
            g_error_free(error);
            return false;
        }
        auto themeChanged = +[](GObject *, GParamSpec *, gpointer data) {
            static_cast<WindowControlsRenderer *>(data)->scheduleRender();
        };
        auto *settings = gtk_settings_get_default();
        for (const char *signal : {"notify::gtk-theme-name", "notify::gtk-application-prefer-dark-theme",
                                   "notify::gtk-interface-color-scheme"}) {
            g_signal_connect(settings, signal, G_CALLBACK(themeChanged), this);
        }
        auto iconsChanged = +[](GtkIconTheme *, gpointer data) {
            static_cast<WindowControlsRenderer *>(data)->scheduleRender();
        };
        g_signal_connect(gtk_icon_theme_get_for_display(gdk_display_get_default()), "changed",
                         G_CALLBACK(iconsChanged), this);
        readRequest();
        g_main_loop_run(m_loop);
        return true;
    }

  private:
    void readRequest()
    {
        g_data_input_stream_read_line_async(
            m_input, G_PRIORITY_DEFAULT, nullptr,
            +[](GObject *stream, GAsyncResult *result, gpointer data) {
                auto *self = static_cast<WindowControlsRenderer *>(data);
                gsize length = 0;
                gchar *line = g_data_input_stream_read_line_finish(G_DATA_INPUT_STREAM(stream), result,
                                                                   &length, nullptr);
                if (!line) {
                    if (self->m_renderSource) {
                        g_source_remove(self->m_renderSource);
                        self->m_renderSource = 0;
                        self->render();
                    }
                    g_main_loop_quit(self->m_loop);
                    return;
                }
                auto request = QJsonDocument::fromJson(QByteArray::fromRawData(line, length));
                g_free(line);
                if (request.isObject()) {
                    self->m_request = request.object();
                    self->scheduleRender();
                }
                self->readRequest();
            },
            this);
    }

    void scheduleRender()
    {
        if (m_request.isEmpty() || m_renderSource)
            return;
        m_renderSource = g_idle_add(
            +[](gpointer data) -> gboolean {
                auto *self = static_cast<WindowControlsRenderer *>(data);
                self->m_renderSource = 0;
                self->render();
                return G_SOURCE_REMOVE;
            },
            this);
    }

    void updateButtons(GtkWidget *controls)
    {
        if (!controls)
            return;
        const auto pressed = m_request["pressed"].toString();
        const auto focused = m_request["focused"].toString();
        for (auto *button = gtk_widget_get_first_child(controls); button;
             button = gtk_widget_get_next_sibling(button)) {
            const auto name = buttonName(button);
            if (name.isEmpty())
                continue;
            if (name == "maximize") {
                auto *icon = gtk_button_get_child(GTK_BUTTON(button));
                const char *iconName =
                    m_request["maximized"].toBool() ? "window-restore-symbolic" : "window-maximize-symbolic";
                if (GTK_IS_IMAGE(icon) && g_strcmp0(gtk_image_get_icon_name(GTK_IMAGE(icon)), iconName) != 0)
                    gtk_image_set_from_icon_name(GTK_IMAGE(icon), iconName);
            }
            const auto state = static_cast<GtkStateFlags>(
                (name == pressed ? GTK_STATE_FLAG_ACTIVE : 0) |
                (name == focused ? GTK_STATE_FLAG_FOCUSED | GTK_STATE_FLAG_FOCUS_VISIBLE : 0));
            constexpr auto inputStates =
                static_cast<GtkStateFlags>(GTK_STATE_FLAG_PRELIGHT | GTK_STATE_FLAG_ACTIVE |
                                           GTK_STATE_FLAG_FOCUSED | GTK_STATE_FLAG_FOCUS_VISIBLE);
            gtk_widget_unset_state_flags(button, static_cast<GtkStateFlags>(inputStates & ~state));
            gtk_widget_set_state_flags(button, state, FALSE);
        }
    }

    void render()
    {
        const auto layout = m_request["layout"].toString();
        auto *header = GTK_HEADER_BAR(m_header);
        const auto layoutUtf8 = layout.toUtf8();
        if (g_strcmp0(gtk_header_bar_get_decoration_layout(header), layoutUtf8.constData()) != 0)
            gtk_header_bar_set_decoration_layout(header, layoutUtf8.constData());

        if (m_request["maximized"].toBool())
            gtk_widget_add_css_class(m_window, "maximized");
        else
            gtk_widget_remove_css_class(m_window, "maximized");
        if (m_request["active"].toBool())
            gtk_widget_unset_state_flags(m_window, GTK_STATE_FLAG_BACKDROP);
        else
            gtk_widget_set_state_flags(m_window, GTK_STATE_FLAG_BACKDROP, FALSE);

        auto *left = windowControls(m_header, GTK_PACK_START);
        auto *right = windowControls(m_header, GTK_PACK_END);
        updateButtons(left);
        updateButtons(right);
        updateHover(m_header, m_request["hovered"].toString());
        // This subtree is mapped for snapshots but has no normal GTK layout pass.
        refreshStyle(m_header);

        int width = 0;
        int height = 0;
        gtk_widget_measure(m_header, GTK_ORIENTATION_HORIZONTAL, -1, nullptr, &width, nullptr, nullptr);
        gtk_widget_measure(m_header, GTK_ORIENTATION_VERTICAL, width, nullptr, &height, nullptr, nullptr);
        gtk_widget_allocate(m_header, width, height, -1, nullptr);

        const auto scale = std::clamp(m_request["scale"].toDouble(1), 1.0, 4.0);
        const auto reply = QJsonDocument(QJsonObject{{"layout", layout},
                                                     {"left", frameFor(left, m_renderer, scale)},
                                                     {"right", frameFor(right, m_renderer, scale)}})
                               .toJson(QJsonDocument::Compact);
        if (std::fwrite(reply.constData(), 1, reply.size(), stdout) != size_t(reply.size()) ||
            std::fputc('\n', stdout) == EOF || std::fflush(stdout) == EOF)
            g_main_loop_quit(m_loop);
    }

    GtkWidget *m_window;
    GtkWidget *m_header;
    GskRenderer *m_renderer;
    GMainLoop *m_loop;
    GDataInputStream *m_input;
    QJsonObject m_request;
    guint m_renderSource = 0;
};

} // namespace

int main()
{
    if (!gtk_init_check()) {
        g_printerr("Clavis GTK window controls: no GTK display\n");
        return 1;
    }
    // The offscreen widget has no compositor-driven paint loop for CSS transitions.
    g_object_set(gtk_settings_get_default(), "gtk-enable-animations", FALSE, nullptr);
    WindowControlsRenderer renderer;
    return renderer.run() ? 0 : 1;
}
