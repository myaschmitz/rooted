import React from "react";
import { Platform } from "react-native";
import { Stack } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { ThemeProvider, useTheme } from "../contexts/ThemeContext";
import { AuthGuard } from "../components/AuthGuard";
import { ErrorBoundary } from "../components/ErrorBoundary";
import { QUERY_CLIENT_CONFIG, calculateRetryDelay } from "../constants/domain";
import { CacheInvalidationService } from "../services/CacheInvalidationService";
import { useBreakpoint } from "../hooks/useBreakpoint";
import { useRefreshOnAppResume } from "../hooks/useRefreshOnAppResume";
import { WebModalProvider } from "../contexts/WebModalContext";
import { AlertProvider } from "../contexts/AlertContext";
import { VercelAnalytics } from "../components/VercelAnalytics";
import HeaderFallbackBack from "../components/HeaderFallbackBack";
import { MonitoringService } from "../services/MonitoringService";

MonitoringService.init();

// Create a client with optimized cache settings for plant care app
const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: QUERY_CLIENT_CONFIG.DEFAULT_STALE_TIME,
      gcTime: QUERY_CLIENT_CONFIG.DEFAULT_GC_TIME,
      retry: QUERY_CLIENT_CONFIG.RETRY_COUNT,
      retryDelay: calculateRetryDelay,
      refetchOnWindowFocus: false, // Don't refetch when app comes back to foreground
      refetchOnReconnect: true, // Refetch when internet reconnects
    },
    mutations: {
      retry: QUERY_CLIENT_CONFIG.MUTATION_RETRY_COUNT,
    },
  },
});

// Set the query client for cache invalidation service
CacheInvalidationService.setDefaultQueryClient(queryClient);

/**
 * When a form is the first screen in the stack (opened from a link, or after
 * a refresh on web), the header has no back arrow. Supply one that leads to
 * the form's plant instead.
 */
function fallbackBackOptions(
  navigation: { canGoBack: () => boolean },
  route: { params?: object },
) {
  if (navigation.canGoBack()) return {};
  const plantId = (route.params as { plantId?: string } | undefined)?.plantId;
  return {
    headerLeft: ({ tintColor }: { tintColor?: string }) => (
      <HeaderFallbackBack tintColor={tintColor} plantId={plantId} />
    ),
  };
}

function ThemedStack() {
  const { theme } = useTheme();
  const { isWide } = useBreakpoint();
  const isDesktopWeb = Platform.OS === "web" && isWide;

  return (
    <>
      <StatusBar
        style={theme.colors.statusBar === "light-content" ? "light" : "dark"}
      />
      <Stack
        screenOptions={{
          headerStyle: {
            backgroundColor: theme.colors.surface,
          },
          headerTintColor: theme.colors.text,
          headerTitleStyle: {
            color: theme.colors.text,
          },
          // On desktop web, hide the default Stack header for non-tab screens
          // since we have the sidebar for navigation context
          ...(isDesktopWeb
            ? {
                headerShown: true,
                headerStyle: {
                  backgroundColor: theme.colors.background,
                },
              }
            : {}),
        }}
      >
        <Stack.Screen
          name="welcome"
          options={{
            headerShown: false,
            title: "Welcome",
          }}
        />
        <Stack.Screen name="(tabs)" options={{ headerShown: false }} />
        <Stack.Screen
          name="plant/[id]"
          options={{
            title: "Plant Details",
            headerBackTitle: "My Plants",
          }}
        />
        <Stack.Screen
          name="add-plant"
          options={{
            title: "Add Plant",
            headerBackTitle: "Back",
          }}
        />
        <Stack.Screen
          name="edit-plant"
          options={{
            title: "Edit Plant",
            headerBackTitle: "Back",
          }}
        />
        <Stack.Screen
          name="log-care"
          options={({ navigation, route }) => ({
            title: "Log Event",
            headerBackTitle: "Back",
            ...fallbackBackOptions(navigation, route),
          })}
        />
        <Stack.Screen
          name="edit-care-event"
          options={({ navigation, route }) => ({
            title: "Edit Event",
            headerBackTitle: "Back",
            ...fallbackBackOptions(navigation, route),
          })}
        />
        <Stack.Screen
          name="event/[id]"
          options={{
            title: "Event Details",
            headerBackTitle: "Back",
          }}
        />
        <Stack.Screen
          name="theme-settings"
          options={{
            title: "Theme Settings",
            headerBackTitle: "Back",
          }}
        />
        <Stack.Screen
          name="add-tag"
          options={{
            title: "Add Tag",
            headerBackTitle: "Plant Details",
          }}
        />        <Stack.Screen
          name="propagate"
          options={{
            title: "Propagate",
            headerBackTitle: "Plant Details",
          }}
        />
        <Stack.Screen
          name="link-propagation"
          options={{
            title: "Link Propagation",
            headerBackTitle: "Plant Details",
          }}
        />
        <Stack.Screen
          name="archived-plants"
          options={{
            title: "Archived Plants",
            headerBackTitle: "Settings",
          }}
        />
      </Stack>
    </>
  );
}

function RootLayout() {
  useRefreshOnAppResume(queryClient);

  return (
    <QueryClientProvider client={queryClient}>
      <ThemeProvider>
        <ErrorBoundary>
          <AlertProvider>
            <WebModalProvider>
              <ThemedStack />
              <VercelAnalytics />
            </WebModalProvider>
          </AlertProvider>
        </ErrorBoundary>
      </ThemeProvider>
    </QueryClientProvider>
  );
}

export default MonitoringService.wrap(RootLayout);
