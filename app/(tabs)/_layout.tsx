import React, { useEffect } from 'react';
import { logger } from "../../utils/logger";
import { View, Platform, StyleSheet, TouchableOpacity } from 'react-native';
import { Tabs, router } from 'expo-router';
import { AppInitializer } from '../../utils/AppInitializer';
import { Home, Settings, CalendarDays, Plus } from 'lucide-react-native';
import { useTheme } from '../../contexts/ThemeContext';
import { useWebModal } from '../../contexts/WebModalContext';
import { useBreakpoint } from '../../hooks/useBreakpoint';
import { AuthGuard } from '../../components/AuthGuard';
import WebSidebar from '../../components/WebSidebar';

export default function TabLayout() {
  const { theme } = useTheme();
  const { isWide } = useBreakpoint();
  const isDesktopWeb = Platform.OS === 'web' && isWide;
  const { openModal } = useWebModal();

  useEffect(() => {
    logger.debug('TabLayout: Starting app initialization...');
    AppInitializer.initialize()
      .then(() => {
        logger.debug('TabLayout: App initialization completed successfully');
      })
      .catch((error) => {
        console.error('TabLayout: App initialization failed:', error);
      });
  }, []);

  return (
    <AuthGuard>
      <View style={[styles.root, isDesktopWeb && styles.rootDesktop]}>
        {isDesktopWeb && <WebSidebar />}
        <View style={styles.content}>
          <Tabs
            screenOptions={{
              headerShown: !isDesktopWeb,
              headerStyle: {
                backgroundColor: theme.colors.surface,
              },
              headerTintColor: theme.colors.text,
              tabBarActiveTintColor: theme.colors.primary,
              tabBarInactiveTintColor: theme.colors.textSecondary,
              tabBarStyle: isDesktopWeb
                ? { display: 'none' }
                : {
                    backgroundColor: theme.colors.surface,
                    borderTopWidth: 1,
                    borderTopColor: theme.colors.border,
                  },
            }}
          >
            <Tabs.Screen
              name="index"
              options={{
                title: 'Plants',
                tabBarIcon: ({ color, size }) => <Home size={size} color={color} />,
                headerTitle: 'My Plants',
                headerRight: ({ tintColor }) => (
                  <TouchableOpacity
                    style={styles.headerButton}
                    onPress={() =>
                      openModal('add-plant') || router.navigate('/add-plant')
                    }
                    accessibilityRole="button"
                    accessibilityLabel="Add plant"
                  >
                    <Plus size={24} color={tintColor ?? theme.colors.text} />
                  </TouchableOpacity>
                ),
              }}
            />
            <Tabs.Screen
              name="calendar"
              options={{
                title: 'Calendar',
                tabBarIcon: ({ color, size }) => <CalendarDays size={size} color={color} />,
                headerTitle: 'Calendar',
              }}
            />
            <Tabs.Screen
              name="settings"
              options={{
                title: 'Settings',
                tabBarIcon: ({ color, size }) => <Settings size={size} color={color} />,
                headerTitle: 'Settings',
              }}
            />
          </Tabs>
        </View>
      </View>
    </AuthGuard>
  );
}

const styles = StyleSheet.create({
  root: {
    flex: 1,
  },
  rootDesktop: {
    flexDirection: 'row',
  },
  content: {
    flex: 1,
  },
  headerButton: {
    width: 44,
    height: 44,
    marginRight: 4,
    alignItems: 'center',
    justifyContent: 'center',
  },
});
