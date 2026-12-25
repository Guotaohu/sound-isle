import { Want } from '@kit.AbilityKit';
import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { Card } from '../playback/Card';

/** Keeps the list of desktop cards and gives a new card what was playing last. */
export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const id = want.parameters?.[formInfo.FormParam.IDENTITY_KEY] as string | undefined;
    const dir = this.context.filesDir;
    if (id) {
      Card.setCards(dir, Card.cards(dir).filter((c: string) => c !== id).concat(id));
    }
    return Card.binding(dir, want.parameters?.[formInfo.FormParam.DIMENSION_KEY] === formInfo.FormDimension.Dimension_2_4);
  }

  onRemoveForm(formId: string): void {
    const dir = this.context.filesDir;
    Card.setCards(dir, Card.cards(dir).filter((c: string) => c !== formId));
  }
}
