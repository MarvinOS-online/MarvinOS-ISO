/* Qt6 helper: "Show" toggle on Calamares LUKS EncryptWidget passphrase fields.
 * Scoped to EncryptWidget only; disabled once /run/marvinos-showpw.disable exists
 * (created at start of Calamares exec) so it cannot interfere with install jobs.
 */
#include <QApplication>
#include <QChildEvent>
#include <QCoreApplication>
#include <QEvent>
#include <QFile>
#include <QLineEdit>
#include <QStyle>
#include <QTimer>
#include <QToolButton>
#include <QWidget>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <thread>

static std::atomic_bool g_started{false};
static std::atomic_bool g_disabled{false};

static bool disableRequested()
{
    if (g_disabled.load())
        return true;
    if (QFile::exists(QStringLiteral("/run/marvinos-showpw.disable"))
        || QFile::exists(QStringLiteral("/tmp/marvinos-showpw.disable"))) {
        g_disabled.store(true);
        return true;
    }
    return false;
}

static bool underEncryptWidget(QWidget *w)
{
    for (QWidget *p = w; p; p = p->parentWidget()) {
        const char *cn = p->metaObject() ? p->metaObject()->className() : "";
        if (cn && QByteArray(cn).contains("EncryptWidget"))
            return true;
    }
    return false;
}

class RevealButton : public QToolButton
{
public:
    explicit RevealButton(QLineEdit *edit)
        : QToolButton(edit)
        , m_edit(edit)
    {
        setObjectName(QStringLiteral("marvinosShowPw"));
        setText(QStringLiteral("Show"));
        setCheckable(true);
        setCursor(Qt::ArrowCursor);
        setFocusPolicy(Qt::NoFocus);
        setToolTip(QStringLiteral("Show or hide passphrase"));
        setStyleSheet(QStringLiteral(
            "QToolButton { border: 1px solid #888; border-radius: 3px;"
            " padding: 1px 6px; background: #f5f5f5; font-size: 11px; }"
            "QToolButton:checked { background: #ddeeff; }"));
        connect(this, &QToolButton::toggled, this, [this](bool on) {
            if (!m_edit)
                return;
            m_edit->setEchoMode(on ? QLineEdit::Normal : QLineEdit::Password);
            setText(on ? QStringLiteral("Hide") : QStringLiteral("Show"));
        });
        reposition();
    }

    void reposition()
    {
        if (!m_edit)
            return;
        adjustSize();
        const int frame = m_edit->style()->pixelMetric(QStyle::PM_DefaultFrameWidth);
        const int x = m_edit->width() - width() - frame - 3;
        const int y = (m_edit->height() - height()) / 2;
        move(qMax(0, x), qMax(0, y));
        m_edit->setTextMargins(0, 0, width() + 6, 0);
    }

protected:
    bool eventFilter(QObject *obj, QEvent *ev) override
    {
        if (obj == m_edit
            && (ev->type() == QEvent::Resize || ev->type() == QEvent::Show)) {
            reposition();
        }
        return QToolButton::eventFilter(obj, ev);
    }

private:
    QLineEdit *m_edit;
};

static void enhance(QLineEdit *edit)
{
    if (disableRequested())
        return;
    if (!edit || edit->property("_marvinos_showpw").toBool())
        return;
    if (edit->echoMode() != QLineEdit::Password
        && edit->echoMode() != QLineEdit::PasswordEchoOnEdit)
        return;
    if (!underEncryptWidget(edit))
        return;
    edit->setProperty("_marvinos_showpw", true);
    auto *btn = new RevealButton(edit);
    edit->installEventFilter(btn);
    btn->show();
    btn->raise();
    btn->reposition();
}

class AppFilter : public QObject
{
public:
    using QObject::QObject;

protected:
    bool eventFilter(QObject *obj, QEvent *ev) override
    {
        if (disableRequested())
            return QObject::eventFilter(obj, ev);
        if (ev->type() == QEvent::Show || ev->type() == QEvent::Polish
            || ev->type() == QEvent::PolishRequest) {
            if (auto *edit = qobject_cast<QLineEdit *>(obj))
                enhance(edit);
        }
        if (ev->type() == QEvent::ChildAdded) {
            if (auto *ce = static_cast<QChildEvent *>(ev)) {
                if (ce->child())
                    ce->child()->installEventFilter(this);
            }
        }
        return QObject::eventFilter(obj, ev);
    }
};

static void install()
{
    if (disableRequested())
        return;
    QApplication *app = qobject_cast<QApplication *>(QCoreApplication::instance());
    if (!app)
        return;
    auto *filter = new AppFilter(app);
    app->installEventFilter(filter);
    for (QWidget *w : app->allWidgets()) {
        w->installEventFilter(filter);
        if (auto *edit = qobject_cast<QLineEdit *>(w))
            enhance(edit);
    }
}

static void stripSelfFromLdPreload()
{
    const char *env = std::getenv("LD_PRELOAD");
    if (!env || !*env)
        return;
    std::string cur(env);
    std::string out;
    size_t start = 0;
    while (start <= cur.size()) {
        size_t end = cur.find(':', start);
        if (end == std::string::npos)
            end = cur.size();
        std::string tok = cur.substr(start, end - start);
        if (!tok.empty() && tok.find("libmarvinos-showpw") == std::string::npos) {
            if (!out.empty())
                out += ':';
            out += tok;
        }
        if (end == cur.size())
            break;
        start = end + 1;
    }
    if (out.empty())
        unsetenv("LD_PRELOAD");
    else
        setenv("LD_PRELOAD", out.c_str(), 1);
}

__attribute__((constructor)) static void marvinos_showpw_init()
{
    // Critical: prevent Calamares child processes (chroot, dpkg, apt-get,
    // shellprocess) from inheriting LD_PRELOAD — once remove-live purges
    // calamares/libqt6widgets6 inside the target, inherited LD_PRELOAD crashes
    // every chroot command with exit 127 (missing libQt6Widgets.so.6).
    stripSelfFromLdPreload();

    bool expected = false;
    if (!g_started.compare_exchange_strong(expected, true))
        return;
    if (auto *f = std::fopen("/tmp/marvinos-showpw.log", "a")) {
        std::fputs("marvinos-showpw: qt6 ctor (stripped LD_PRELOAD)\n", f);
        std::fclose(f);
    }

    std::thread([]() {
        for (int i = 0; i < 600; ++i) {
            if (disableRequested())
                return;
            if (qobject_cast<QApplication *>(QCoreApplication::instance()))
                break;
            std::this_thread::sleep_for(std::chrono::milliseconds(50));
        }
        QApplication *app = qobject_cast<QApplication *>(QCoreApplication::instance());
        if (!app || disableRequested())
            return;
        QTimer::singleShot(0, app, []() { install(); });
    }).detach();
}
