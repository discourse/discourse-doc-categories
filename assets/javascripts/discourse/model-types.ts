interface SidebarLink {
  text: string;
  href: string;
  topic_id?: number;
  topic_title?: string;
  custom_title?: boolean;
}

interface SidebarSection {
  id: number;
  text: string;
  full?: true;
  links?: SidebarLink[];
  items?: (
    | (SidebarSection & { type: "section" })
    | (SidebarLink & { type: "link" })
  )[];
}

declare module "discourse/models/category" {
  interface CategoryFields {
    /** Visible sidebar sections. An empty array blocks inheritance from a parent category. */
    doc_category_index?: SidebarSection[] | null;
    /** Whether a direct index has reached the limit for stored sections. */
    doc_index_section_limit_reached?: boolean;
    /** Persisted automatic section in the admin category editor. */
    doc_index_auto_section_id?: number | null;
    /** Full section tree when the public sidebar omits a saved section. */
    doc_index_editor_sections?: SidebarSection[] | null;
    /** Revision of the sidebar returned to an admin editing this category. */
    doc_index_revision?: string;
  }
}

export {};
