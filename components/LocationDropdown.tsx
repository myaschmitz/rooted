import React, { useState, useEffect, useMemo } from 'react';
import {
  View,
  Text,
  StyleSheet,
  TextInput,
  TouchableOpacity,
  Pressable,
  ScrollView,
  Modal,
  Platform,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { LocationService, PlantLocation } from '../services/LocationService';
import { useTheme } from '../contexts/ThemeContext';
import { ChevronDown, X, MapPin, Plus, Check, Search } from 'lucide-react-native';

import { formStyles } from '../styles/FormStyles';

interface LocationDropdownProps {
  value: string;
  onValueChange: (value: string) => void;
  placeholder?: string;
  style?: any;
}

const isWeb = Platform.OS === 'web';

/**
 * Location picker. On phones it opens as a slide-up page sheet (like the
 * app's other pickers) so the keyboard never pushes it around; on web it is a
 * fixed-height centered dialog that doesn't resize as the list filters.
 */
export default function LocationDropdown({
  value,
  onValueChange,
  placeholder = "Select or enter location",
  style
}: LocationDropdownProps) {
  const { theme } = useTheme();
  const [isOpen, setIsOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState('');
  const [locations, setLocations] = useState<PlantLocation[]>([]);

  useEffect(() => {
    let active = true;

    const loadLocations = async () => {
      try {
        const allLocations = await LocationService.getAllLocations();
        if (active) setLocations(allLocations);
      } catch (error) {
        console.error('Failed to load locations:', error);
      }
    };

    loadLocations();
    return () => {
      active = false;
    };
  }, []);

  const trimmedQuery = searchQuery.trim();

  const filteredLocations = useMemo(() => {
    if (!trimmedQuery) return locations;
    const query = trimmedQuery.toLowerCase();
    return locations.filter(location =>
      location.name.toLowerCase().includes(query)
    );
  }, [trimmedQuery, locations]);

  const exactMatch = useMemo(
    () =>
      locations.find(
        loc => loc.name.toLowerCase() === trimmedQuery.toLowerCase()
      ),
    [trimmedQuery, locations]
  );

  const close = () => {
    setIsOpen(false);
    setSearchQuery('');
  };

  const choose = (locationName: string) => {
    onValueChange(locationName);
    close();
  };

  const handleSubmit = () => {
    if (!trimmedQuery) return;
    choose(exactMatch ? exactMatch.name : trimmedQuery);
  };

  const styles = createStyles(theme);

  const searchField = (
    <View style={styles.searchContainer}>
      <View style={styles.searchBox}>
        <Search size={18} color={theme.colors.textTertiary} />
        <TextInput
          style={styles.searchInput}
          value={searchQuery}
          onChangeText={setSearchQuery}
          placeholder="Search or add a location"
          placeholderTextColor={theme.colors.textTertiary}
          autoCapitalize="words"
          autoCorrect={false}
          returnKeyType="done"
          onSubmitEditing={handleSubmit}
          // Only focus on web: on phones, opening straight into the keyboard
          // hides most of the list and is what made the old picker jump.
          autoFocus={isWeb}
        />
        {searchQuery ? (
          <TouchableOpacity
            onPress={() => setSearchQuery('')}
            hitSlop={8}
            accessibilityLabel="Clear search"
          >
            <X size={16} color={theme.colors.textTertiary} />
          </TouchableOpacity>
        ) : null}
      </View>
    </View>
  );

  const list = (
    <ScrollView
      style={styles.locationsList}
      contentContainerStyle={styles.locationsListContent}
      keyboardShouldPersistTaps="handled"
      keyboardDismissMode="on-drag"
    >
      {trimmedQuery && !exactMatch ? (
        <TouchableOpacity style={styles.locationItem} onPress={handleSubmit}>
          <View style={[styles.iconBubble, styles.iconBubbleCreate]}>
            <Plus size={18} color={theme.colors.primary} />
          </View>
          <View style={styles.locationInfo}>
            <Text style={styles.createNewText} numberOfLines={1}>
              Add "{trimmedQuery}"
            </Text>
            <Text style={styles.locationCount}>New location</Text>
          </View>
        </TouchableOpacity>
      ) : null}

      {filteredLocations.map((location) => {
        const selected = location.name === value;
        return (
          <TouchableOpacity
            key={location.id}
            style={styles.locationItem}
            onPress={() => choose(location.name)}
            accessibilityRole="button"
            accessibilityState={{ selected }}
          >
            <View style={[styles.iconBubble, selected && styles.iconBubbleSelected]}>
              <MapPin
                size={18}
                color={selected ? theme.colors.primary : theme.colors.textSecondary}
              />
            </View>
            <View style={styles.locationInfo}>
              <Text
                style={[styles.locationName, selected && styles.locationNameSelected]}
                numberOfLines={1}
              >
                {location.name}
              </Text>
              {location.plant_count != null ? (
                <Text style={styles.locationCount}>
                  {location.plant_count} plant{location.plant_count !== 1 ? 's' : ''}
                </Text>
              ) : null}
            </View>
            {selected ? <Check size={20} color={theme.colors.primary} /> : null}
          </TouchableOpacity>
        );
      })}

      {filteredLocations.length === 0 && !trimmedQuery ? (
        <View style={styles.emptyState}>
          <Text style={styles.emptyStateText}>No locations yet</Text>
          <Text style={styles.emptyStateSubtext}>
            Type a room above to add your first location
          </Text>
        </View>
      ) : null}
    </ScrollView>
  );

  return (
    <View style={[styles.container, style]}>
      <TouchableOpacity
        style={styles.dropdownButton}
        onPress={() => setIsOpen(true)}
        accessibilityRole="button"
        accessibilityLabel={value ? `Location: ${value}` : placeholder}
      >
        <Text
          style={[styles.dropdownText, !value && styles.placeholderText]}
          numberOfLines={1}
        >
          {value || placeholder}
        </Text>
        <ChevronDown size={18} color={theme.colors.textTertiary} />
      </TouchableOpacity>

      {isWeb ? (
        <Modal
          visible={isOpen}
          transparent
          animationType="fade"
          onRequestClose={close}
        >
          <View style={styles.webOverlay}>
            <Pressable style={StyleSheet.absoluteFill} onPress={close} />
            <View style={styles.webDialog}>
              <View style={styles.webHeader}>
                <Text style={styles.sheetTitle}>Location</Text>
                <TouchableOpacity
                  style={styles.closeButton}
                  onPress={close}
                  accessibilityLabel="Close"
                >
                  <X size={16} color={theme.colors.textSecondary} />
                </TouchableOpacity>
              </View>
              {searchField}
              {list}
            </View>
          </View>
        </Modal>
      ) : (
        <Modal
          visible={isOpen}
          animationType="slide"
          presentationStyle="pageSheet"
          onRequestClose={close}
        >
          <SafeAreaView
            style={styles.sheet}
            edges={Platform.OS === 'android' ? ['top', 'bottom'] : ['bottom']}
          >
            <View style={styles.sheetHeader}>
              <TouchableOpacity onPress={close} hitSlop={8} style={styles.sheetHeaderSide}>
                <Text style={styles.sheetAction}>Cancel</Text>
              </TouchableOpacity>
              <Text style={styles.sheetTitle}>Location</Text>
              <View style={styles.sheetHeaderSide} />
            </View>
            {searchField}
            {list}
          </SafeAreaView>
        </Modal>
      )}
    </View>
  );
}

const createStyles = (theme: any) => {
  const form = formStyles(theme);
  return StyleSheet.create({
    container: {
      position: 'relative',
    },
    dropdownButton: { ...form.input, flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center' },
    dropdownText: {
      fontSize: 16,
      color: theme.colors.text,
      flex: 1,
    },
    placeholderText: {
      color: theme.colors.textTertiary,
    },

    /* Native page sheet */
    sheet: { flex: 1, backgroundColor: theme.colors.surface },
    sheetHeader: { ...form.sheetHeader, borderBottomWidth: 0 },
    sheetHeaderSide: { minWidth: 64 },
    sheetTitle: form.sheetTitle,
    sheetAction: form.sheetAction,

    /* Web dialog: fixed height so filtering never resizes or re-centers it */
    webOverlay: { flex: 1, backgroundColor: theme.colors.overlay, justifyContent: 'center', alignItems: 'center', padding: 20 },
    webDialog: { backgroundColor: theme.colors.surface, borderRadius: 20, width: '100%', maxWidth: 440, height: 480, maxHeight: '85%', overflow: 'hidden' },
    webHeader: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', paddingLeft: 20, paddingRight: 14, paddingVertical: 12 },
    closeButton: {
      width: 30,
      height: 30,
      borderRadius: 15,
      backgroundColor: theme.colors.surfaceSecondary,
      justifyContent: 'center',
      alignItems: 'center',
    },

    searchContainer: { paddingHorizontal: 16, paddingBottom: 8 },
    searchBox: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: 8,
      backgroundColor: theme.colors.surfaceSecondary,
      borderRadius: 12,
      paddingHorizontal: 12,
    },
    searchInput: {
      flex: 1,
      fontSize: 16,
      color: theme.colors.text,
      paddingVertical: 11,
      ...(isWeb ? { outlineStyle: 'none' as any } : {}),
    },

    locationsList: { flex: 1 },
    locationsListContent: { paddingHorizontal: 16, paddingBottom: 24 },
    locationItem: { flexDirection: 'row', alignItems: 'center', gap: 12, paddingVertical: 10, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: theme.colors.border },
    iconBubble: { width: 36, height: 36, borderRadius: 18, backgroundColor: theme.colors.surfaceSecondary, justifyContent: 'center', alignItems: 'center' },
    iconBubbleSelected: { backgroundColor: theme.colors.primaryLight },
    iconBubbleCreate: { backgroundColor: theme.colors.primaryLight },
    locationInfo: {
      flex: 1,
    },
    locationName: { fontSize: 16, color: theme.colors.text },
    locationNameSelected: { fontWeight: '600', color: theme.colors.primary },
    locationCount: { fontSize: 13, color: theme.colors.textTertiary, marginTop: 1 },
    createNewText: { fontSize: 16, fontWeight: '600', color: theme.colors.primary },
    emptyState: { paddingVertical: 32, paddingHorizontal: 16, alignItems: 'center', gap: 4 },
    emptyStateText: { fontSize: 15, fontWeight: '600', color: theme.colors.textSecondary },
    emptyStateSubtext: {
      fontSize: 14,
      color: theme.colors.textTertiary,
      textAlign: 'center',
    },
  });
};
