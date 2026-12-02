import React from 'react';
import { Platform, StyleSheet, TouchableOpacity } from 'react-native';
import { ArrowLeft, ChevronLeft } from 'lucide-react-native';
import { leaveToPlant } from '../hooks/useModalNav';

interface HeaderFallbackBackProps {
  tintColor?: string;
  plantId?: string;
}

/**
 * Header back arrow for a form opened with nothing behind it (a link, or a
 * refresh on web), where the stack would otherwise show no arrow at all.
 * Takes the user to the plant, or to My Plants when the plant isn't known.
 */
export default function HeaderFallbackBack({
  tintColor,
  plantId,
}: HeaderFallbackBackProps) {
  return (
    <TouchableOpacity
      onPress={() => leaveToPlant(plantId)}
      accessibilityRole="button"
      accessibilityLabel={plantId ? 'Back to plant' : 'Back to My Plants'}
      hitSlop={8}
      style={styles.button}
    >
      {Platform.OS === 'ios' ? (
        <ChevronLeft size={28} color={tintColor} />
      ) : (
        <ArrowLeft size={24} color={tintColor} />
      )}
    </TouchableOpacity>
  );
}

const styles = StyleSheet.create({
  button: {
    // Matches the spacing of the stack's own back button.
    marginLeft: Platform.OS === 'ios' ? -8 : 11,
    marginRight: Platform.OS === 'ios' ? 0 : 22,
    padding: 4,
    ...(Platform.OS === 'web' ? { cursor: 'pointer' as any } : {}),
  },
});
