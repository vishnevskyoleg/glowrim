#include "win/ui_window.hpp"
#include "core/displays.hpp"
#include <cmath>
#include <commctrl.h>
#include <dwmapi.h>
#include <oleacc.h>
#include <stdexcept>
#include <uxtheme.h>
#include <vssym32.h>
#include <windowsx.h>

namespace glow {
namespace {
constexpr wchar_t formClass[] = L"Glowrim.Window";
constexpr UINT refreshMessage = WM_APP+20;
constexpr UINT_PTR hoverTimer = 1, hintTimer = 2;

RECT workArea(HMONITOR monitor) {
    MONITORINFO info{};
    info.cbSize = sizeof(info);
    if (!GetMonitorInfoW(monitor,&info)) return {0,0,1024,720};
    return info.rcWork;
}
bool radio(Kind k) { return k == Kind::Tab || k == Kind::Card || k == Kind::Tile; }
bool painted(Kind k) { return radio(k) || k == Kind::Check; }
bool dropped(HWND combo) { return SendMessageW(combo,CB_GETDROPPEDSTATE,0,0) != 0; }

// The name for a screen reader. "&&" is the sign itself, a single one would underline a letter.
// A list without a label in front of it: a screen reader gets the name from here.
void nameControl(HWND control, const std::string& name) {
    constexpr CLSID maker = {0xb5f8350b,0x0548,0x48b1,{0xa6,0xee,0x88,0xbd,0x00,0xb4,0xa5,0xe7}};    // CLSID_AccPropServices
    constexpr IID iid = {0x6e26e776,0x04f0,0x495d,{0x80,0xe4,0x33,0x30,0x35,0x2e,0x31,0x69}};     // IID_IAccPropServices
    constexpr MSAAPROPID what = {0x608d3df8,0x8128,0x4aa7,{0xa4,0x28,0xf5,0x5e,0x49,0x26,0x72,0x91}}; // PROPID_ACC_NAME
    IAccPropServices* names = nullptr;
    if (FAILED(CoCreateInstance(maker,nullptr,CLSCTX_INPROC_SERVER,iid,reinterpret_cast<void**>(&names)))) return;
    names->SetHwndPropStr(control,DWORD(OBJID_CLIENT),CHILDID_SELF,what,wide(name).c_str());
    names->Release();
}
std::wstring caption(const Item& item) {
    std::wstring s = wide(item.note.empty() ? item.text : item.text+", "+item.note);
    if (item.kind == Kind::Label) return s;
    for (std::size_t i = 0; (i = s.find(L'&',i)) != s.npos; i += 2) s.insert(i,1,L'&');
    return s;
}
// Windows 10 1703 and later. The import library of llvm-mingw does not have it.
HTHEME buttonTheme(HWND window, UINT dpi) {
    using Open = HTHEME (WINAPI*)(HWND,LPCWSTR,UINT);
    static const auto open = reinterpret_cast<Open>(reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"uxtheme.dll"),"OpenThemeDataForDpi")));
    return open ? open(window,VSCLASS_BUTTON,dpi) : OpenThemeData(window,VSCLASS_BUTTON);
}
void setText(HWND window, const std::wstring& text) {
    std::wstring now(std::size_t(GetWindowTextLengthW(window))+1,L'\0');
    now.resize(std::size_t(GetWindowTextW(window,now.data(),int(now.size()))));
    if (now != text) SetWindowTextW(window,text.c_str());
}
}

// The hint about the battery is a small window in the corner. It must not take the keyboard.
DWORD UiWindow::style() const {
    return hint() ? WS_POPUP|WS_BORDER|WS_CLIPCHILDREN : WS_CAPTION|WS_SYSMENU|WS_MINIMIZEBOX|WS_CLIPCHILDREN|WS_VSCROLL;
}
DWORD UiWindow::extended() const {
    return WS_EX_CONTROLPARENT|(hint() ? WS_EX_NOACTIVATE|WS_EX_TOPMOST|WS_EX_TOOLWINDOW : 0ul);
}

UiWindow::UiWindow(Host& host, UiActions& actions, Page page) : host_(host), actions_(actions), page_(page), theme_(readTheme()) {
    const INITCOMMONCONTROLSEX common{sizeof(INITCOMMONCONTROLSEX),ICC_STANDARD_CLASSES|ICC_BAR_CLASSES};
    InitCommonControlsEx(&common);
    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.hInstance = host.instance();
    wc.lpfnWndProc = proc;
    wc.lpszClassName = formClass;
    wc.hCursor = LoadCursorW(nullptr,IDC_ARROW);
    wc.hIcon = LoadIconW(host.instance(),MAKEINTRESOURCEW(1));
    if (!RegisterClassExW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) throw std::runtime_error("no settings window class");
    // Starts on the display with the pointer, so the right scale is known from the first moment.
    // The hint goes where the garland is lit: a film on the main display must not get it.
    POINT at{};
    if (hint()) {
        const Rect lit = host.litDisplay();
        if (!lit.empty()) { const Rect born = birthplace(lit); at = {born.x,born.y}; }
    } else {
        GetCursorPos(&at);
        const RECT work = workArea(MonitorFromPoint(at,MONITOR_DEFAULTTONEAREST));
        const Rect born = birthplace({int(work.left),int(work.top),int(work.right-work.left),int(work.bottom-work.top)});
        at = {born.x,born.y};
    }
    window_ = CreateWindowExW(extended(),formClass,L"Glowrim",style(),at.x,at.y,100,100,
                              nullptr,nullptr,host.instance(),this);
    if (!window_) throw std::runtime_error("no settings window");
    try {
        retheme();
        arrange();
    } catch (...) { DestroyWindow(window_); deleteFonts(); if (back_) DeleteObject(back_); throw; }
    SendMessageW(window_,WM_CHANGEUISTATE,MAKEWPARAM(UIS_INITIALIZE,0),0);
}
UiWindow::~UiWindow() {
    if (window_) DestroyWindow(window_);
    deleteFonts();
    if (back_) DeleteObject(back_);
}

int UiWindow::px(double dip) const { return int(std::lround(dip*scale_)); }
HFONT UiWindow::font(Style style) const {
    switch (style) {
    case Style::Title: return title_;
    case Style::Strong: return strong_;
    case Style::Small: return small_;
    default: return body_;
    }
}
HWND UiWindow::control(int item) const {
    const auto c = controls_.find(item);
    return c == controls_.end() ? nullptr : c->second.window;
}
const Item* UiWindow::item(HWND control) const {
    const auto c = control ? controls_.find(GetDlgCtrlID(control)) : controls_.end();
    return c == controls_.end() || c->second.window != control ? nullptr : &c->second.item;
}

void UiWindow::show() {
    if (hint()) {
        const int round = 2; // DWMWCP_ROUND, a popup has square corners otherwise
        DwmSetWindowAttribute(window_,33,&round,sizeof(round));
        ShowWindow(window_,SW_SHOWNOACTIVATE);
        SetTimer(window_,hintTimer,20000,nullptr); // as on Mac
        NotifyWinEvent(EVENT_SYSTEM_ALERT,window_,OBJID_CLIENT,CHILDID_SELF);
        return;
    }
    ShowWindow(window_,IsIconic(window_) ? SW_RESTORE : SW_SHOW);
    SetForegroundWindow(window_);
    if (!item(GetFocus())) {
        // The chosen model of the first start, the open tab of the settings.
        const HWND start = control(page_ == Page::Welcome ? id::Model+int(host_.settings().model) : id::Tab+int(page_));
        if (start) SetFocus(start);
    }
}
void UiWindow::refresh() {
    if (pending_ || !window_) return;
    pending_ = PostMessageW(window_,refreshMessage,0,0) != 0;
}
void UiWindow::close() { if (window_) PostMessageW(window_,WM_CLOSE,0,0); }
void UiWindow::page(Page p) {
    if (page_ == p || page_ > Page::About) return;
    KillTimer(window_,hoverTimer);
    turned_ = true;
    page_ = p;
    scroll_ = 0;
    refresh();
}

void UiWindow::deleteFonts() {
    for (HFONT* f : {&body_,&strong_,&title_,&small_}) {
        if (*f) DeleteObject(*f);
        *f = nullptr;
    }
}
void UiWindow::fonts(double scale, const char* face) {
    if (scale == scale_ && face_ == face) return;
    scale_ = scale;
    face_ = face;
    deleteFonts();
    const std::wstring name = wide(face_);
    auto make = [&](double size, int weight) {
        return CreateFontW(-px(size),0,0,0,weight,FALSE,FALSE,FALSE,DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,
                           CLEARTYPE_QUALITY,DEFAULT_PITCH|FF_DONTCARE,name.c_str());
    };
    body_ = make(14,FW_NORMAL);
    strong_ = make(14,FW_SEMIBOLD);
    title_ = make(20,FW_SEMIBOLD);
    small_ = make(12,FW_NORMAL);
    for (auto& [number,c] : controls_) SendMessageW(c.window,WM_SETFONT,WPARAM(font(c.item.style)),FALSE);
}

void UiWindow::arrange() {
    const FormState state = actions_.formState(page_);
    const UINT dpi = GetDpiForWindow(window_);
    const RECT work = workArea(MonitorFromWindow(window_,MONITOR_DEFAULTTONEAREST));
    RECT frame{};
    AdjustWindowRectExForDpi(&frame,style() & ~WS_VSCROLL,FALSE,extended(),dpi);
    const int bar = GetSystemMetricsForDpi(SM_CXVSCROLL,dpi);
    const int roomW = work.right-work.left-(frame.right-frame.left)-bar, roomH = work.bottom-work.top-(frame.bottom-frame.top);
    // Windows text size enlarges the whole window. A narrow display limits it: nothing may stick out sideways.
    const double width = hint() ? 380 : page_ == Page::Welcome ? 640 : 880;
    fonts(std::max(.5,std::min(dpi/96.*textScale(),roomW/width)),languageInfo(state.language).font);

    const HDC dc = GetDC(window_);
    const Measure measure = [&](const std::string& text, Style style, int maxWidth) {
        const HGDIOBJ old = SelectObject(dc,font(style));
        const std::wstring s = wide(text);
        RECT r{0,0,maxWidth ? maxWidth : 1,0};
        DrawTextW(dc,s.c_str(),int(s.size()),&r,DT_CALCRECT|DT_NOPREFIX|(maxWidth ? DT_WORDBREAK : DT_SINGLELINE));
        SelectObject(dc,old);
        return Extent{int(r.right),int(r.bottom)};
    };
    const Form next = form(state,scale_,measure);
    ReleaseDC(window_,dc);
    setText(window_,wide(text(hint() ? Text::LowBattery : page_ == Page::Welcome ? Text::WelcomeTitle : Text::SettingsTitle,state.language)));
    sync(next);

    view_ = std::min(form_.height,std::max(roomH,px(200)));
    const bool scrolls = view_ < form_.height;
    const int w = form_.width+(scrolls ? bar : 0)+int(frame.right-frame.left), h = view_+int(frame.bottom-frame.top);
    RECT now{};
    GetWindowRect(window_,&now);
    int x = now.left, y = now.top;
    if (hint()) {
        const int margin = px(12);
        x = work.right-w-margin;
        y = work.bottom-h-margin;
        placed_ = true;
    } else if (!placed_) {
        x = work.left+(work.right-work.left-w)/2;
        y = work.top+(work.bottom-work.top-h)/2;
        placed_ = true;
    } else if (now.right-now.left == w && now.bottom-now.top == h) {
        // Same size: stays where the person put it, partly outside of the display too.
        scrollTo(scroll_);
        return;
    }
    x = std::max(int(work.left),std::min(x,int(work.right)-w));
    y = std::max(int(work.top),std::min(y,int(work.bottom)-h));
    SetWindowPos(window_,nullptr,x,y,w,h,SWP_NOZORDER|SWP_NOACTIVATE);
    scrollTo(scroll_);
}

void UiWindow::scrollTo(int y) {
    scroll_ = std::clamp(y,0,std::max(0,form_.height-view_));
    if (hint()) { place(); return; }
    SCROLLINFO info{};
    info.cbSize = sizeof(info);
    info.fMask = SIF_PAGE|SIF_RANGE|SIF_POS;
    info.nMax = form_.height-1;
    info.nPage = UINT(view_);
    info.nPos = scroll_;
    SetScrollInfo(window_,SB_VERT,&info,TRUE); // Windows hides the bar when everything fits
    place();
}
void UiWindow::place() {
    HDWP batch = BeginDeferWindowPos(int(controls_.size()));
    for (auto& [number,c] : controls_) {
        const Rect r = c.item.rect;
        RECT now{};
        GetWindowRect(c.window,&now);
        MapWindowPoints(nullptr,window_,reinterpret_cast<POINT*>(&now),2);
        const bool combo = c.item.kind == Kind::Combo; // its height is set by the font, the list is separate
        if (now.left == r.x && now.top == r.y-scroll_ && now.right == r.right() && (combo || now.bottom == r.bottom()-scroll_)) continue;
        if (batch) batch = DeferWindowPos(batch,c.window,nullptr,r.x,r.y-scroll_,r.w,combo ? r.h+px(240) : r.h,SWP_NOZORDER|SWP_NOACTIVATE);
    }
    if (batch) EndDeferWindowPos(batch);
}
void UiWindow::reveal(HWND c) {
    const Item* i = item(c);
    if (!i || view_ >= form_.height) return;
    const int margin = px(16);
    if (i->rect.y-margin < scroll_) scrollTo(i->rect.y-margin);
    else if (i->rect.bottom()+margin > scroll_+view_) scrollTo(i->rect.bottom()+margin-view_);
}

void UiWindow::sync(const Form& next) {
    form_ = next;
    const HWND focused = GetFocus();
    bool lost = false;
    std::map<int,const Item*> wanted;
    for (const Item& i : form_.items) wanted[i.id] = &i;
    for (auto c = controls_.begin(); c != controls_.end();) {
        const auto w = wanted.find(c->first);
        const Item& old = c->second.item;
        // Labels are numbered in order, so on another page the same number is another label.
        if (w != wanted.end() && w->second->kind == old.kind && w->second->style == old.style && w->second->right == old.right) { ++c; continue; }
        lost = lost || c->second.window == focused;
        const HWND gone = c->second.window;
        c = controls_.erase(c);
        DestroyWindow(gone);
    }
    HWND after = nullptr;
    for (const Item& i : form_.items) {
        const auto found = controls_.find(i.id);
        if (found == controls_.end()) create(i,after);
        else {
            update(found->second,i,false);
            // Tab goes in the z-order.
            if (GetWindow(found->second.window,GW_HWNDPREV) != after)
                SetWindowPos(found->second.window,after ? after : HWND_TOP,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE);
        }
        after = controls_.at(i.id).window;
    }
    if (lost) if (const HWND tab = control(id::Tab+int(page_))) SetFocus(tab);
}
void UiWindow::create(const Item& i, HWND after) {
    const wchar_t* type = L"BUTTON";
    DWORD style = WS_CHILD|WS_VISIBLE|WS_CLIPSIBLINGS;
    // Arrow keys stay inside a group. Windows gives the Tab stop to the chosen radio button itself.
    if (!radio(i.kind) || i.first) style |= WS_GROUP;
    switch (i.kind) {
    case Kind::Label: type = L"STATIC"; style |= SS_NOPREFIX|(i.right ? SS_RIGHT : SS_LEFT); break;
    case Kind::Tab: case Kind::Card: case Kind::Tile: style |= BS_AUTORADIOBUTTON; break;
    case Kind::Check: style |= WS_TABSTOP|BS_AUTOCHECKBOX; break;
    case Kind::Button: style |= WS_TABSTOP|(i.main ? BS_DEFPUSHBUTTON : BS_PUSHBUTTON); break;
    case Kind::Combo: type = L"COMBOBOX"; style |= WS_TABSTOP|WS_VSCROLL|CBS_DROPDOWNLIST|CBS_HASSTRINGS; break;
    case Kind::Slider: type = TRACKBAR_CLASSW; style |= WS_TABSTOP|TBS_HORZ|TBS_NOTICKS; break;
    }
    const Rect r = i.rect;
    const HWND made = CreateWindowExW(0,type,caption(i).c_str(),style,r.x,r.y-scroll_,r.w,r.h,window_,
                                      reinterpret_cast<HMENU>(INT_PTR(i.id)),host_.instance(),nullptr);
    if (!made) throw std::runtime_error("no control");
    Control& c = controls_[i.id];
    c.window = made;
    SetWindowPos(made,after ? after : HWND_TOP,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE);
    SendMessageW(made,WM_SETFONT,WPARAM(font(i.style)),FALSE);
    themeControl(made,i.kind,theme_);
    if (i.kind == Kind::Slider) {
        SendMessageW(made,TBM_SETRANGE,FALSE,MAKELPARAM(30,100));
        SendMessageW(made,TBM_SETLINESIZE,0,1);
        SendMessageW(made,TBM_SETPAGESIZE,0,10);
    }
    update(c,i,true);
}
void UiWindow::update(Control& c, const Item& i, bool fresh) {
    const Item old = std::exchange(c.item,i);
    if (!fresh) setText(c.window,caption(i));
    if ((IsWindowEnabled(c.window) == 0) != i.disabled) EnableWindow(c.window,!i.disabled);
    switch (i.kind) {
    case Kind::Tab: case Kind::Card: case Kind::Tile: case Kind::Check:
        if ((SendMessageW(c.window,BM_GETCHECK,0,0) == BST_CHECKED) != i.on) SendMessageW(c.window,BM_SETCHECK,i.on ? BST_CHECKED : BST_UNCHECKED,0);
        break;
    case Kind::Combo:
        if (!i.text.empty() && (fresh || old.text != i.text)) nameControl(c.window,i.text);
        if (i.id == id::Snowfall) EnableWindow(c.window,host_.settings().snow);
        // Never under the hands of the person: an open list is refreshed after it closes.
        if (!fresh && dropped(c.window)) { c.item.lines = old.lines; break; }
        if (SendMessageW(c.window,CB_GETITEMHEIGHT,WPARAM(-1),0) != i.rect.h-px(6)) {
            SendMessageW(c.window,CB_SETITEMHEIGHT,WPARAM(-1),i.rect.h-px(6));
            SendMessageW(c.window,CB_SETITEMHEIGHT,0,px(28));
        }
        if (fresh || old.lines != i.lines) {
            SendMessageW(c.window,CB_RESETCONTENT,0,0);
            for (const auto& line : i.lines) SendMessageW(c.window,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(wide(line).c_str()));
        }
        if (SendMessageW(c.window,CB_GETCURSEL,0,0) != i.value) SendMessageW(c.window,CB_SETCURSEL,WPARAM(INT_PTR(i.value)),0);
        break;
    case Kind::Slider:
        if (SendMessageW(c.window,TBM_GETPOS,0,0) != i.value) SendMessageW(c.window,TBM_SETPOS,TRUE,i.value);
        break;
    default: break;
    }
}

void UiWindow::retheme() {
    theming_ = true;
    theme_ = readTheme();
    if (back_) DeleteObject(back_);
    back_ = CreateSolidBrush(colorref(theme_.back));
    themeWindow(window_,theme_);
    for (auto& [number,c] : controls_) themeControl(c.window,c.item.kind,theme_);
    theming_ = false;
    RedrawWindow(window_,nullptr,nullptr,RDW_INVALIDATE|RDW_ERASE|RDW_ALLCHILDREN|RDW_FRAME);
}

// Cards, tiles, tabs and check boxes stay native buttons for the keyboard and screen readers.
// Only their picture is ours, because the native one has no dark look.
LRESULT UiWindow::draw(const NMCUSTOMDRAW& d) {
    const Item* i = item(d.hdr.hwndFrom);
    if (!i || !painted(i->kind)) return CDRF_DODEFAULT;
    // A button asks before it erases and stops there if it hears "skip", so this is the moment to draw.
    if (d.dwDrawStage != CDDS_PREERASE && d.dwDrawStage != CDDS_PREPAINT) return CDRF_SKIPDEFAULT;
    RECT box{};
    GetClientRect(d.hdr.hwndFrom,&box);
    const int w = box.right, h = box.bottom;
    if (w <= 0 || h <= 0) return CDRF_SKIPDEFAULT;
    const bool on = SendMessageW(d.hdr.hwndFrom,BM_GETCHECK,0,0) == BST_CHECKED;
    const bool hot = d.uItemState & CDIS_HOT, pressed = d.uItemState & CDIS_SELECTED;
    const bool focus = GetFocus() == d.hdr.hwndFrom && !(SendMessageW(d.hdr.hwndFrom,WM_QUERYUISTATE,0,0) & UISF_HIDEFOCUS);
    const double one = std::max(1.,std::floor(scale_)), two = std::max(2.,std::round(2*scale_));

    Image picture(w,h);
    const RectF all{0,0,double(w),double(h)};
    auto inset = [](RectF r, double by) { return RectF{r.x+by,r.y+by,r.w-2*by,r.h-2*by}; };
    fillRound(picture,inset(all,-w-h),0,theme_.back);
    RECT words{0,0,w,h};
    RectF ring = all;
    double corner = px(5);
    const int pad = px(4);
    if (i->kind == Kind::Card) {
        const Rect image{pad,pad,w-2*pad,(w-2*pad)*202/360};
        ring = {0,0,double(w),double(image.h+2*pad)};
        corner = px(8);
        if (on) { fillRound(picture,ring,corner,theme_.accent); fillRound(picture,inset(ring,two),corner-two,theme_.back); }
        else if (hot) { fillRound(picture,ring,corner,theme_.stroke); fillRound(picture,inset(ring,one),corner-one,theme_.back); }
        drawPicture(picture,actions_.picture(Model(i->id-id::Model)),image,px(5));
        words = {pad,image.bottom()+2*pad,w-pad,h};
    } else if (i->kind == Kind::Tile) {
        const double line = on ? two : one;
        fillRound(picture,all,corner,on ? theme_.accent : theme_.stroke);
        fillRound(picture,inset(all,line),corner-line,hot || pressed ? theme_.hot : theme_.card);
    } else if (i->kind == Kind::Tab) {
        if (hot) fillRound(picture,all,corner,theme_.hot);
        const double mark = std::max(2.,std::round(3*scale_)), length = px(20);
        if (on) fillRound(picture,{(w-length)/2,h-mark-one,length,mark},mark/2,theme_.accent);
    }
    if (focus) {
        // A frame of its own color, drawn over the edge only.
        const Image inside = picture;
        const RectF r = i->kind == Kind::Card ? inset(ring,two) : all;
        fillRound(picture,r,corner,theme_.text);
        const int edge = int(two);
        for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x)
            if (x < r.x+edge || y < r.y+edge || x >= r.x+r.w-edge || y >= r.y+r.h-edge) continue;
            else picture.at(x,y) = inside.at(x,y);
    }

    Bitmap buffer(d.hdc,w,h);
    buffer.write(picture);
    const HDC dc = buffer.dc();
    SetBkMode(dc,TRANSPARENT);
    auto say = [&](const std::string& text, RECT r, Style style, unsigned color, UINT format) {
        const HGDIOBJ old = SelectObject(dc,font(style));
        const std::wstring s = wide(text);
        SetTextColor(dc,colorref(color));
        DrawTextW(dc,s.c_str(),int(s.size()),&r,format|DT_NOPREFIX);
        SelectObject(dc,old);
    };
    if (i->kind == Kind::Card) say(i->text,words,Style::Small,theme_.text,DT_CENTER|DT_WORDBREAK);
    else if (i->kind == Kind::Tab) say(i->text,words,on ? Style::Strong : Style::Body,on || hot ? theme_.text : theme_.secondary,DT_CENTER|DT_VCENTER|DT_SINGLELINE);
    else if (i->kind == Kind::Tile) {
        say(i->text,{pad,px(8),w-pad,px(30)},Style::Body,theme_.text,DT_CENTER|DT_SINGLELINE);
        say(i->note,{pad,px(30),w-pad,h-pad},Style::Small,theme_.secondary,DT_CENTER|DT_SINGLELINE|DT_END_ELLIPSIS);
    } else {
        const int size = px(16), left = px(4), top = (h-size)/2;
        RECT mark{left,top,left+size,top+size};
        if (const HTHEME t = buttonTheme(d.hdr.hwndFrom,UINT(std::lround(96*scale_)))) {
            const int state = (on ? CBS_CHECKEDNORMAL : CBS_UNCHECKEDNORMAL)+(i->disabled ? 3 : pressed ? 2 : hot ? 1 : 0);
            DrawThemeBackground(t,dc,BP_CHECKBOX,state,&mark,nullptr);
            CloseThemeData(t);
        } else DrawFrameControl(dc,&mark,DFC_BUTTON,DFCS_BUTTONCHECK|(on ? DFCS_CHECKED : 0u)|(i->disabled ? DFCS_INACTIVE : 0u));
        say(i->text,{left+size+px(8),0,w,h},Style::Body,i->disabled ? theme_.secondary : theme_.text,DT_LEFT|DT_VCENTER|DT_SINGLELINE);
    }
    BitBlt(d.hdc,0,0,w,h,dc,0,0,SRCCOPY);
    return CDRF_SKIPDEFAULT;
}

void UiWindow::askReset() {
    const Language l = host_.language();
    const std::wstring ask = wide(text(Text::ResetAsk,l)), details = wide(text(Text::ResetDetails,l));
    std::wstring yes = wide(text(Text::ResetButton,l));
    if (!yes.empty() && yes.back() == L'\u2026') yes.pop_back();
    const std::wstring no = wide(text(Text::Cancel,l));
    const TASKDIALOG_BUTTON buttons[] = {{100,yes.c_str()},{IDCANCEL,no.c_str()}};
    TASKDIALOGCONFIG c{};
    c.cbSize = sizeof(c);
    c.hwndParent = window_;
    c.dwFlags = TDF_ALLOW_DIALOG_CANCELLATION|TDF_POSITION_RELATIVE_TO_WINDOW;
    c.pszWindowTitle = L"Glowrim";
    c.pszMainInstruction = ask.c_str();
    c.pszContent = details.c_str();
    c.cButtons = 2;
    c.pButtons = buttons;
    c.nDefaultButton = IDCANCEL;
    int pressed = 0;
    if (SUCCEEDED(TaskDialogIndirect(&c,&pressed,nullptr,nullptr)) && pressed == 100)
        actions_.changeSettings(resetSettings(host_.settings()));
}

void UiWindow::click(int number, HWND from) {
    if (number >= id::Tab && number < id::Tab+3) {
        page(Page(number-id::Tab));
        return;
    }
    switch (number) {
    case id::Toggle: {
        const Settings& s = host_.settings();
        host_.command(actions_.formState(page_).hidden || !s.enabled ? Command::Show : Command::Hide,1); // 1: lamp after lamp
        return;
    }
    case id::Releases: case id::Source: case id::License: case id::AuthorSite: actions_.follow(window_,number); return;
    case id::Reset: askReset(); return;
    case id::Updates: actions_.checkUpdates(window_); return;
    case id::CalmHour: actions_.calmHour(); refresh(); return;
    case id::CalmYes: actions_.calmOnBattery(); PostMessageW(window_,WM_CLOSE,0,0); return;
    case id::Done: if (!actions_.finishWelcome()) { refresh(); return; } [[fallthrough]];
    case id::CalmNo: PostMessageW(window_,WM_CLOSE,0,0); return;
    }
    const Item* i = item(from);
    if (!i) return;
    const int value = i->kind == Kind::Check ? int(SendMessageW(from,BM_GETCHECK,0,0) == BST_CHECKED)
                    : i->kind == Kind::Combo ? int(SendMessageW(from,CB_GETCURSEL,0,0))
                    : i->kind == Kind::Slider ? int(SendMessageW(from,TBM_GETPOS,0,0)) : 1;
    if (page_ == Page::Welcome && number == id::Autostart) {
        actions_.offerLaunch(value != 0);
        refresh();
        return;
    }
    Settings s = host_.settings();
    if (applyItem(s,number,value)) actions_.changeSettings(s);
    hover(0,false); // after the choice: the garland that was tried stays and is not built again
    refresh(); // the control shows what was really set
}

// A card or a mode under the resting pointer is shown on the screen at once, as on Mac.
void UiWindow::hover(int number, bool inside) {
    KillTimer(window_,hoverTimer);
    hover_ = inside ? number : 0;
    if (hover_) SetTimer(window_,hoverTimer,200,nullptr);
    else if (std::exchange(trying_,false)) actions_.tryOut(0);
}

bool UiWindow::message(MSG& m) {
    if (!window_ || (m.hwnd != window_ && !IsChild(window_,m.hwnd))) return false;
    if (m.message == WM_MOUSEWHEEL) {
        // The wheel scrolls the window. It must not change a value that happens to have the focus.
        const Item* i = item(m.hwnd);
        if (i && i->kind == Kind::Combo && dropped(m.hwnd)) return false;
        UINT lines = 3;
        SystemParametersInfoW(SPI_GETWHEELSCROLLLINES,0,&lines,0);
        if (view_ < form_.height) scrollTo(scroll_-MulDiv(GET_WHEEL_DELTA_WPARAM(m.wParam),int(std::min(lines,20u))*px(24),WHEEL_DELTA));
        return true;
    }
    if (m.message == WM_KEYDOWN && m.wParam == VK_RETURN) {
        const Item* i = item(m.hwnd);
        if (!i || i->kind != Kind::Combo || !dropped(m.hwnd)) {
            const auto main = std::ranges::find_if(form_.items,[](const Item& v) { return v.main; });
            const HWND target = i && i->kind == Kind::Button ? m.hwnd : main != form_.items.end() ? control(main->id) : nullptr;
            if (target) SendMessageW(target,BM_CLICK,0,0);
            return true;
        }
    }
    // Ctrl+Tab and Ctrl+Page Down turn the pages, as in other settings windows.
    if (m.message == WM_KEYDOWN && page_ <= Page::About && GetKeyState(VK_CONTROL) < 0
        && (m.wParam == VK_TAB || m.wParam == VK_NEXT || m.wParam == VK_PRIOR)) {
        const bool back = m.wParam == VK_PRIOR || (m.wParam == VK_TAB && GetKeyState(VK_SHIFT) < 0);
        const int next = (int(page_)+(back ? 2 : 1))%3;
        page(Page(next));
        if (const HWND tab = control(id::Tab+next)) SetFocus(tab);
        SendMessageW(window_,WM_CHANGEUISTATE,MAKEWPARAM(UIS_CLEAR,UISF_HIDEFOCUS),0); // the keyboard is in use: show where it is
        return true;
    }
    const HWND before = GetFocus();
    const bool taken = IsDialogMessageW(window_,&m) != 0;
    if (window_ && GetFocus() != before) reveal(GetFocus());
    return taken;
}

LRESULT UiWindow::handle(UINT m, WPARAM w, LPARAM l) {
    switch (m) {
    case refreshMessage:
        pending_ = false;
        arrange();
        if (std::exchange(turned_,false)) {
            // The card under a resting pointer goes away without saying "left". Its garland is taken back
            // after the page is on the screen: that takes a moment, and the person waits for the page.
            RedrawWindow(window_,nullptr,nullptr,RDW_UPDATENOW|RDW_ALLCHILDREN);
            hover(0,false);
        }
        return 0;
    case WM_ERASEBKGND: {
        RECT r{};
        GetClientRect(window_,&r);
        FillRect(HDC(w),&r,back_);
        return 1;
    }
    case WM_CTLCOLORSTATIC: case WM_CTLCOLORBTN: {
        const Item* i = item(HWND(l));
        const Style style = i ? i->style : Style::Body;
        SetTextColor(HDC(w),colorref(style == Style::Secondary ? theme_.secondary : style == Style::Error ? theme_.error : theme_.text));
        SetBkColor(HDC(w),colorref(theme_.back));
        return reinterpret_cast<LRESULT>(back_);
    }
    case WM_CTLCOLORLISTBOX:
        if (!theme_.dark) break;
        SetTextColor(HDC(w),colorref(theme_.text));
        SetBkColor(HDC(w),colorref(theme_.back));
        return reinterpret_cast<LRESULT>(back_);
    case WM_NOTIFY: {
        const auto header = reinterpret_cast<const NMHDR*>(l);
        if (header->code == NM_CUSTOMDRAW && item(header->hwndFrom)) return draw(*reinterpret_cast<const NMCUSTOMDRAW*>(l));
        if (header->code == BCN_HOTITEMCHANGE) if (const Item* i = item(header->hwndFrom); i && (i->kind == Kind::Card || i->kind == Kind::Tile))
        {
            // The next card says "entered" before the last one says "left": only the current one may end the preview.
            const bool entered = reinterpret_cast<const NMBCHOTITEM*>(l)->dwFlags & HICF_ENTERING;
            if (entered || hover_ == i->id) hover(i->id,entered && !i->on);
        }
        break;
    }
    case WM_TIMER:
        KillTimer(window_,w);
        if (w == hintTimer) PostMessageW(window_,WM_CLOSE,0,0);
        else if (w == hoverTimer && hover_) {
            trying_ = true;
            actions_.tryOut(hover_);
        }
        return 0;
    case WM_MOUSEACTIVATE:
        if (hint()) return MA_NOACTIVATE;
        break;
    case WM_COMMAND:
        if (!l) { if (LOWORD(w) == IDCANCEL) PostMessageW(window_,WM_CLOSE,0,0); return 0; }
        // CBN_SELCHANGE is 1, BN_CLICKED is 0.
        if (const Item* i = item(HWND(l))) {
            if (HIWORD(w) == (i->kind == Kind::Combo ? CBN_SELCHANGE : BN_CLICKED) && i->kind != Kind::Label) click(LOWORD(w),HWND(l));
            else if (i->kind == Kind::Combo && HIWORD(w) == CBN_CLOSEUP) refresh();
        }
        return 0;
    case WM_HSCROLL:
        if (item(HWND(l))) click(GetDlgCtrlID(HWND(l)),HWND(l));
        return 0;
    case WM_VSCROLL: {
        SCROLLINFO info{};
        info.cbSize = sizeof(info);
        info.fMask = SIF_TRACKPOS;
        GetScrollInfo(window_,SB_VERT,&info);
        switch (LOWORD(w)) {
        case SB_LINEUP: scrollTo(scroll_-px(40)); break;
        case SB_LINEDOWN: scrollTo(scroll_+px(40)); break;
        case SB_PAGEUP: scrollTo(scroll_-view_*9/10); break;
        case SB_PAGEDOWN: scrollTo(scroll_+view_*9/10); break;
        case SB_THUMBTRACK: case SB_THUMBPOSITION: scrollTo(info.nTrackPos); break;
        }
        return 0;
    }
    case WM_ACTIVATE:
        if (LOWORD(w) == WA_INACTIVE) { if (item(GetFocus())) focus_ = GetFocus(); return 0; }
        break;
    case WM_SETFOCUS:
        if (item(focus_)) SetFocus(focus_);
        return 0;
    case WM_DPICHANGED: {
        const RECT& r = *reinterpret_cast<const RECT*>(l);
        SetWindowPos(window_,nullptr,r.left,r.top,r.right-r.left,r.bottom-r.top,SWP_NOZORDER|SWP_NOACTIVATE);
        refresh();
        return 0;
    }
    case WM_THEMECHANGED: case WM_SYSCOLORCHANGE:
        if (!theming_) retheme(); // SetWindowTheme itself sends WM_THEMECHANGED
        return 0;
    case WM_SETTINGCHANGE: {
        const Theme next = readTheme();
        if (next.dark != theme_.dark || next.contrast != theme_.contrast) retheme();
        refresh(); // the text size
        break;
    }
    case WM_DISPLAYCHANGE: refresh(); break;
    case WM_CLOSE:
        hover(0,false);
        DestroyWindow(window_);
        return 0;
    }
    return DefWindowProcW(window_,m,w,l);
}
LRESULT CALLBACK UiWindow::proc(HWND window, UINT m, WPARAM w, LPARAM l) noexcept {
    if (m == WM_NCCREATE) {
        const auto self = static_cast<UiWindow*>(reinterpret_cast<const CREATESTRUCTW*>(l)->lpCreateParams);
        self->window_ = window;
        SetWindowLongPtrW(window,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(self));
    }
    const auto self = reinterpret_cast<UiWindow*>(GetWindowLongPtrW(window,GWLP_USERDATA));
    if (!self) return DefWindowProcW(window,m,w,l);
    if (m == WM_NCDESTROY) {
        SetWindowLongPtrW(window,GWLP_USERDATA,0);
        self->controls_.clear();
        self->window_ = nullptr;
        self->pending_ = false;
        return DefWindowProcW(window,m,w,l);
    }
    // A broken settings window must not stop the garland.
    try { return self->handle(m,w,l); }
    catch (...) { return DefWindowProcW(window,m,w,l); }
}
}
