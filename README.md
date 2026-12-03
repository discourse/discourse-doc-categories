# **Discourse Doc Categories** Plugin

For more information, please see: https://meta.discourse.org/t/discourse-doc-categories/322376

With the visual index editor enabled, admins can enter initial section names when creating a Documentation category. When converting a category, they can add its eligible topics on save. In the sidebar editor, **Review topics** lets an admin choose a destination, and **Add all topics** previews the missing topics in new “All topics” sections. When only subcategories have missing topics, **Review subcategory topics** opens with **Include subcategories** checked.

Removing the Documentation type restores the default sidebar on the category and its topics. Adding the type again restores the saved index.

Use **Bulk select** and **Move selected…** to choose a destination and position for several links or sections with the keyboard. Saving the sidebar preserves placements for temporarily unlisted topics. Relisting a topic makes its link visible again.

The **Auto organize…** menu offers independent previews. With a default model configured in Discourse AI, admins can suggest section names from category topics or classify topics into existing sections. From the section preview, **Add sections and suggest topics** adds the new sections to the draft and opens a topic placement preview scoped to them. To organize a bulk import, choose its “All topics” section under **Topics to organize**. The view-based order uses lifetime topic views, summed within each section. Applying a preview changes the draft. Saving the category publishes it. If another edit or a newly published topic changes the sidebar first, the editor asks you to reload and reapply your changes.

When writing a listed topic in a category with a visual index, admins can search for an existing sidebar section in **Optional section** beside the category and tag fields. To create a section, type its name and choose **Create** in the results. The new section stays in the draft until the topic is published. Discarding the draft leaves the index untouched. When editing the first post, the picker shows the current section. Choosing another section or **No section** takes effect when the edit is saved. Admins can also ask AI for a suggestion when publishing a new topic. Topics published without a placement remain available in **Review topics** unless the category already indexes them automatically.
