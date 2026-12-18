/* Qt6 helper: "Show" toggle + confirm mismatch hint on Calamares LUKS
 * EncryptWidget passphrase fields.
 * Scoped to EncryptWidget only; disabled once /run/marvinos-showpw.disable exists
 * (created at start of Calamares exec) so it cannot interfere with install jobs.
 */
#include <QApplication>
#include <QChildEvent>
#include <QCoreApplication>
#include <QEvent>
#include <QFile>
#include <QLabel>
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
#include <vector>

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

static QWidget *encryptWidgetFor(QWidget *w)
{
    for (QWidget *p = w; p; p = p->parentWidget()) {
        const char *cn = p->metaObject() ? p->metaObject()->className() : "";
        if (cn && QByteArray(cn).contains("EncryptWidget"))
            return p;
    }
    return nullptr;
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

static std::vector<QLineEdit *> passphraseEdits(QWidget *enc)
{
    std::vector<QLineEdit *> pw;
    if (!enc)
        return pw;
    for (QLineEdit *e : enc->findChildren<QLineEdit *>()) {
        if (!e)
            continue;
        const auto mode = e->echoMode();
        if (mode == QLineEdit::Password || mode == QLineEdit::PasswordEchoOnEdit
            || e->property("_marvinos_showpw").toBool())
            pw.push_back(e);
    }
    return pw;
}

static void placeMismatchHint(QWidget *enc, QLabel *hint)
{
    if (!enc || !hint)
        return;
    // Host on the EncryptWidget parent so the banner sits in clear space
    // above the "Encrypt" row (not painted over the checkbox/fields).
    QWidget *host = enc->parentWidget() ? enc->parentWidget() : enc;
    if (hint->parentWidget() != host) {
        hint->setParent(host);
    }

    const int maxW = qMax(200, qMin(host->width() - 48, 560));
    hint->setFixedWidth(maxW);
    hint->adjustSize();
    const int h = qMax(hint->sizeHint().height(), 28);

    const QPoint encOrigin = enc->mapTo(host, QPoint(0, 0));
    int x = (host->width() - maxW) / 2;
    // Prefer just above EncryptWidget; if that would clip, use ~1/3 down the page.
    int y = encOrigin.y() - h - 14;
    if (y < 8 || encOrigin.y() < h + 24)
        y = qMax(8, host->height() / 3 - h / 2);

    hint->setGeometry(qMax(8, x), y, maxW, h);
    hint->raise();
}

static QLabel *mismatchHintFor(QWidget *enc)
{
    if (!enc)
        return nullptr;
    if (QWidget *host = enc->parentWidget()) {
        if (auto *h = host->findChild<QLabel *>(QStringLiteral("marvinosLuksMismatch")))
            return h;
    }
    return enc->findChild<QLabel *>(QStringLiteral("marvinosLuksMismatch"));
}

static void refreshMismatch(QWidget *enc)
{
    if (!enc || disableRequested())
        return;
    QLabel *hint = mismatchHintFor(enc);
    if (!hint)
        return;
    const auto pw = passphraseEdits(enc);
    if (pw.size() < 2) {
        hint->setText(QStringLiteral(
            "Enter the encryption passphrase twice (passphrase + confirm)."));
        placeMismatchHint(enc, hint);
        hint->show();
        hint->raise();
        return;
    }
    const QString a = pw[0]->text();
    const QString b = pw[1]->text();
    if (!a.isEmpty() && !b.isEmpty() && a != b) {
        hint->setText(QStringLiteral("The encryption passphrases do not match."));
        placeMismatchHint(enc, hint);
        hint->show();
        hint->raise();
    } else {
        hint->hide();
    }
}

class EncResizeFilter : public QObject
{
public:
    EncResizeFilter(QWidget *enc, QLabel *hint)
        : QObject(enc)
        , m_enc(enc)
        , m_hint(hint)
    {
        enc->installEventFilter(this);
        if (enc->parentWidget())
            enc->parentWidget()->installEventFilter(this);
    }

protected:
    bool eventFilter(QObject *obj, QEvent *ev) override
    {
        Q_UNUSED(obj);
        if (m_hint
            && (ev->type() == QEvent::Resize || ev->type() == QEvent::Show
                || ev->type() == QEvent::Move || ev->type() == QEvent::LayoutRequest)) {
            placeMismatchHint(m_enc, m_hint);
        }
        return QObject::eventFilter(obj, ev);
    }

private:
    QWidget *m_enc;
    QLabel *m_hint;
};

static void ensureMismatchLabel(QWidget *enc)
{
    if (!enc || enc->property("_marvinos_luks_hint").toBool())
        return;
    enc->setProperty("_marvinos_luks_hint", true);

    QWidget *host = enc->parentWidget() ? enc->parentWidget() : enc;
    auto *hint = new QLabel(host);
    hint->setObjectName(QStringLiteral("marvinosLuksMismatch"));
    hint->setStyleSheet(QStringLiteral(
        "QLabel#marvinosLuksMismatch {"
        "  color: #8B1A1A;"
        "  background-color: #FFF3F3;"
        "  border: 1px solid #C44;"
        "  border-radius: 4px;"
        "  padding: 8px 12px;"
        "  font-size: 13px;"
        "  font-weight: 600;"
        "}"));
    hint->setWordWrap(true);
    hint->setAlignment(Qt::AlignCenter);
    hint->setText(QStringLiteral("The encryption passphrases do not match."));
    hint->hide();
    placeMismatchHint(enc, hint);
    new EncResizeFilter(enc, hint);
}

static void enhance(QLineEdit *edit)
{
    if (disableRequested())
        return;
    if (!edit || edit->property("_marvinos_showpw").toBool())
        return;
    if (edit->echoMode() != QLineEdit::Password
        && edit->echoMode() != QLineEdit::PasswordEchoOnEdit)
        return;
    QWidget *enc = encryptWidgetFor(edit);
    if (!enc)
        return;

    // Label passphrase fields clearly so confirm is obvious.
    if (edit->placeholderText().isEmpty()) {
        const auto edits = passphraseEdits(enc);
        int idx = 0;
        for (QLineEdit *e : edits) {
            if (e == edit)
                break;
            ++idx;
        }
        // Current edit is not yet tagged; count existing tagged + this one.
        if (edits.empty() || (edits.size() == 1 && edits[0] == edit) || idx == 0)
            edit->setPlaceholderText(QStringLiteral("Encryption passphrase"));
        else
            edit->setPlaceholderText(QStringLiteral("Confirm encryption passphrase"));
    }

    edit->setProperty("_marvinos_showpw", true);
    auto *btn = new RevealButton(edit);
    edit->installEventFilter(btn);
    btn->show();
    btn->raise();
    btn->reposition();

    ensureMismatchLabel(enc);
    QObject::connect(edit, &QLineEdit::textChanged, enc, [enc](const QString &) {
        refreshMismatch(enc);
    });
    refreshMismatch(enc);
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
        std::fputs("marvinos-showpw: qt6 ctor (stripped LD_PRELOAD; luks mismatch)\n", f);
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
