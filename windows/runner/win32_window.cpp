#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include "utils.h"

Win32Window::Win32Window() {}

Win32Window::~Win32Window() {}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class = kWindowClassName;
  if (!RegisterWindowClass()) {
    return false;
  }

  title_ = title;

  window_handle_ = CreateWindowEx(
      0, window_class, title.c_str(), WS_OVERLAPPEDWINDOW, origin.x, origin.y,
      size.width, size.height, nullptr, nullptr, GetModuleHandle(nullptr),
      this);
  if (!window_handle_) {
    return false;
  }

  // Center the window on the screen.
  RECT rect;
  GetWindowRect(window_handle_, &rect);
  int screen_width = GetSystemMetrics(SM_CXSCREEN);
  int screen_height = GetSystemMetrics(SM_CYSCREEN);
  int x = (screen_width - (rect.right - rect.left)) / 2;
  int y = (screen_height - (rect.bottom - rect.top)) / 2;
  SetWindowPos(window_handle_, nullptr, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER);

  return OnCreate();
}

void Win32Window::Show() {
  ShowWindow(window_handle_, SW_SHOW);
  UpdateWindow(window_handle_);
}

void Win32Window::Destroy() {
  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
}

void Win32Window::SetTitle(const std::wstring& title) {
  title_ = title;
  if (window_handle_) {
    SetWindowText(window_handle_, title.c_str());
  }
}

Win32Window::Size Win32Window::GetSize() const {
  RECT rect;
  GetWindowRect(window_handle_, &rect);
  return Size(rect.right - rect.left, rect.bottom - rect.top);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();
  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);
}

bool Win32Window::OnCreate() {
  return true;
}

void Win32Window::OnDestroy() {}

LRESULT Win32Window::MessageHandler(HWND hwnd,
                                    UINT const message,
                                    WPARAM const wparam,
                                    LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;
    case WM_SIZE: {
      if (child_content_) {
        RECT frame = GetClientArea();
        MoveWindow(child_content_, frame.left, frame.top,
                   frame.right - frame.left, frame.bottom - frame.top, true);
      }
      return 0;
    }
    case WM_DPICHANGED: {
      // Resize the window to the suggested size.
      RECT* rect = reinterpret_cast<RECT*>(lparam);
      SetWindowPos(hwnd, nullptr, rect->left, rect->top, rect->right - rect->left,
                   rect->bottom - rect->top, SWP_NOZORDER | SWP_NOACTIVATE);
      return 0;
    }
    case WM_GETMINMAXINFO: {
      MINMAXINFO* info = reinterpret_cast<MINMAXINFO*>(lparam);
      // The minimum window size, in logical pixels.
      info->ptMinTrackSize.x = 800;
      info->ptMinTrackSize.y = 600;
      return 0;
    }
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}

bool Win32Window::RegisterWindowClass() {
  WNDCLASS window_class = {};
  window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
  window_class.lpszClassName = kWindowClassName;
  window_class.style = CS_HREDRAW | CS_VREDRAW;
  window_class.cbClsExtra = 0;
  window_class.cbWndExtra = 0;
  window_class.hInstance = GetModuleHandle(nullptr);
  window_class.hIcon = LoadIcon(window_class.hInstance, IDI_APPLICATION);
  window_class.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
  window_class.lpszMenuName = nullptr;
  window_class.lpfnWndProc = WndProc;
  return RegisterClass(&window_class) != 0;
}

LRESULT CALLBACK WndProc(HWND const window,
                         UINT const message,
                         WPARAM const wparam,
                         LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));
    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableNonClientDpiScaling(window);
  } else if (Win32Window* that = reinterpret_cast<Win32Window*>(
                 GetWindowLongPtr(window, GWLP_USERDATA))) {
    return that->MessageHandler(window, message, wparam, lparam);
  }
  return DefWindowProc(window, message, wparam, lparam);
}
